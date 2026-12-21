//! The sound on its way to iOS.
//!
//! librespot's player writes decoded audio into a ring buffer of about two
//! seconds; when it is full the player waits, which paces decoding. iOS's
//! audio thread reads from the other end through [`spotifast_render`], a
//! plain C function, because the audio thread must never wait on a lock or
//! allocate. A skip, a seek or a new song flushes what is still in the ring.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use librespot_playback::audio_backend::{Sink, SinkError, SinkResult};
use librespot_playback::convert::Converter;
use librespot_playback::decoder::AudioPacket;
use ringbuf::traits::{Consumer, Observer, Producer, Split};
use ringbuf::{HeapCons, HeapProd, HeapRb};

/// Spotify's audio: stereo at 44.1 kHz.
pub const RATE: u32 = 44_100;
pub const CHANNELS: usize = 2;
/// About two seconds of sound between the player and iOS.
const RING_SAMPLES: usize = RATE as usize * CHANNELS * 2;

/// Counts flushes, so a write waiting for room drops old sound too.
static FLUSHES: AtomicU64 = AtomicU64::new(0);
/// Asks the writing side to stop waiting for room (the player is stopping).
static STOP: AtomicBool = AtomicBool::new(false);
/// Frames iOS has played since the last flush: the position of the sound
/// actually heard, as opposed to the one decoded two seconds ahead.
static PLAYED: AtomicU64 = AtomicU64::new(0);

struct Ring {
    producer: Mutex<Option<HeapProd<f32>>>,
    consumer: Mutex<Option<HeapCons<f32>>>,
}

fn ring() -> &'static Ring {
    static RING: OnceLock<Ring> = OnceLock::new();
    RING.get_or_init(|| {
        let (producer, consumer) = HeapRb::<f32>::new(RING_SAMPLES).split();
        Ring {
            producer: Mutex::new(Some(producer)),
            consumer: Mutex::new(Some(consumer)),
        }
    })
}

/// Drops the sound still waiting, so a change is heard at once.
///
/// The old sound is thrown away here, at once. It used to be thrown away the
/// next time iOS asked for sound, which could be after the new song's first
/// seconds were already decoded into the ring (a preloaded next song, or the
/// audio output just starting): they were thrown away too, and songs began up
/// to two seconds in.
pub fn flush() {
    FLUSHES.fetch_add(1, Ordering::AcqRel);
    // The audio thread only ever try_locks, so this never makes it wait: it
    // plays a moment of silence instead.
    if let Ok(mut slot) = ring().consumer.lock() {
        if let Some(consumer) = slot.as_mut() {
            consumer.clear();
        }
    }
    PLAYED.store(0, Ordering::Relaxed);
}

/// Frames heard since the last flush.
pub fn played_frames() -> u64 {
    PLAYED.load(Ordering::Relaxed)
}

/// Frames decoded but not yet heard.
pub fn queued_frames() -> u64 {
    ring()
        .consumer
        .lock()
        .ok()
        .and_then(|c| c.as_ref().map(|c| (c.occupied_len() / CHANNELS) as u64))
        .unwrap_or(0)
}

/// librespot's sink: the writing end of the ring.
pub struct RingSink {
    producer: Option<HeapProd<f32>>,
}

impl RingSink {
    pub fn new() -> Self {
        STOP.store(false, Ordering::Relaxed);
        Self {
            producer: ring().producer.lock().ok().and_then(|mut p| p.take()),
        }
    }
}

impl Drop for RingSink {
    fn drop(&mut self) {
        if let (Some(producer), Ok(mut slot)) = (self.producer.take(), ring().producer.lock()) {
            *slot = Some(producer);
        }
    }
}

impl Sink for RingSink {
    fn stop(&mut self) -> SinkResult<()> {
        Ok(())
    }

    fn write(&mut self, packet: AudioPacket, converter: &mut Converter) -> SinkResult<()> {
        if self.producer.is_none() {
            // Signing in again: the old player's sink may have let go of the
            // ring only after this one was made.
            self.producer = ring().producer.lock().ok().and_then(|mut p| p.take());
        }
        let Some(producer) = self.producer.as_mut() else {
            return Err(SinkError::NotConnected("the sound is already taken".into()));
        };
        let AudioPacket::Samples(samples) = packet else {
            return Ok(());
        };
        let samples = converter.f64_to_f32(&samples);
        let flushes = FLUSHES.load(Ordering::Acquire);
        let mut rest: &[f32] = &samples;
        while !rest.is_empty() {
            let pushed = producer.push_slice(rest);
            rest = &rest[pushed..];
            if rest.is_empty()
                || STOP.load(Ordering::Relaxed)
                || FLUSHES.load(Ordering::Acquire) != flushes
            {
                break;
            }
            // Full: iOS is playing what is there. Wait for room.
            std::thread::sleep(Duration::from_millis(10));
        }
        Ok(())
    }
}

/// Fills `out` with `frames` frames of interleaved stereo for iOS. Returns
/// how many came from the player; the rest is silence. Called on iOS's
/// audio thread: it neither waits nor allocates.
///
/// # Safety
/// `out` must point to `frames * 2` writable floats.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_render(out: *mut f32, frames: u32) -> u32 {
    let wanted = frames as usize * CHANNELS;
    if out.is_null() {
        return 0;
    }
    let out = unsafe { std::slice::from_raw_parts_mut(out, wanted) };
    let Ok(mut slot) = ring().consumer.try_lock() else {
        out.fill(0.0);
        return 0;
    };
    let Some(consumer) = slot.as_mut() else {
        out.fill(0.0);
        return 0;
    };
    // Whole frames only, so left and right never swap.
    let ready = consumer.occupied_len() / CHANNELS * CHANNELS;
    let got = consumer.pop_slice(&mut out[..ready.min(wanted)]);
    out[got..].fill(0.0);
    let frames_got = (got / CHANNELS) as u32;
    PLAYED.fetch_add(u64::from(frames_got), Ordering::Relaxed);
    frames_got
}

/// Lets a waiting write give up, when the player stops.
pub fn stop_waiting() {
    STOP.store(true, Ordering::Relaxed);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn render(frames: u32) -> Vec<f32> {
        let mut out = vec![9.0f32; frames as usize * CHANNELS];
        unsafe { spotifast_render(out.as_mut_ptr(), frames) };
        out
    }

    /// A new song's start, decoded before iOS asks for sound again, is heard
    /// from its very first sample (it used to be thrown away with the old song).
    #[test]
    fn a_new_song_starts_at_its_first_sample() {
        let mut producer = ring().producer.lock().unwrap().take().unwrap();
        // The old song, still waiting in the ring.
        producer.push_slice(&vec![0.5f32; 4000]);
        // Skip: flush, then the new song is decoded at once (preloaded).
        flush();
        let new_song: Vec<f32> = (1..=2000).map(|i| i as f32).collect();
        producer.push_slice(&new_song);
        // Only now does iOS ask for sound.
        let out = render(1000);
        assert_eq!(&out[..], &new_song[..], "the new song's start was lost or mixed with the old one");
        assert_eq!(played_frames(), 1000);
        // A seek works the same way.
        producer.push_slice(&vec![0.25f32; 2000]);
        flush();
        producer.push_slice(&[7.0, 7.0, 8.0, 8.0]);
        let out = render(2);
        assert_eq!(out, vec![7.0, 7.0, 8.0, 8.0], "a seek lost the sound at the new spot");
        *ring().producer.lock().unwrap() = Some(producer);
    }
}
