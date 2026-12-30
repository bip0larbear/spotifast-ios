//! The sound on its way to iOS.
//!
//! librespot's player writes decoded audio into a ring buffer of about two
//! seconds; when it is full the player waits, which paces decoding. iOS's
//! audio thread reads from the other end through [`spotifast_render`], a
//! plain C function, because the audio thread must never wait on a lock or
//! allocate. A skip, a seek or a new song flushes what is still in the ring.
//!
//! Crossfade: there are two rings. When a song is about to end, its last
//! seconds are already decoded and waiting; [`fade_over`] sets that ring aside
//! to fade out and gives the next song the empty one, so two songs are heard
//! with one player. Nothing is copied, so iOS's audio thread never waits.

use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use librespot_playback::audio_backend::{Sink, SinkError, SinkResult};
use librespot_playback::convert::Converter;
use librespot_playback::decoder::AudioPacket;
use ringbuf::traits::{Consumer, Observer, Producer, Split};
use ringbuf::{HeapCons, HeapProd, HeapRb};

use crate::remover::{self, Hand, Tap};

/// Spotify's audio: stereo at 44.1 kHz.
pub const RATE: u32 = 44_100;
pub const CHANNELS: usize = 2;
/// Ten seconds of decoded sound between the player and iOS. It was two: a
/// short hold-up (decoding at 2× speed, a slow download, the phone busy with
/// the screen off) emptied it and the music stopped for a moment.
const RING_SAMPLES: usize = RATE as usize * CHANNELS * 10;
/// The fade at either side of a gap: 10 ms, so a gap is soft, not a click.
const FADE_FRAMES: usize = 441;

/// Counts flushes, so a write waiting for room drops old sound too.
static FLUSHES: AtomicU64 = AtomicU64::new(0);
/// The newest writer's number. A writer that finds a higher one is an old
/// player's: it stops waiting for room and lets go of the ring.
static NEWEST: AtomicU64 = AtomicU64::new(0);
/// How long a new player waits for an old one to let go of the ring.
const HAND_OVER: Duration = Duration::from_secs(20);
/// Frames iOS has played since the last flush: the position of the sound
/// actually heard, as opposed to the one decoded two seconds ahead.
static PLAYED: AtomicU64 = AtomicU64::new(0);
/// The ring ran dry mid-song (sound had played since the last flush).
static STARVING: AtomicBool = AtomicBool::new(false);
/// Times the sound ran dry and came back: gaps heard mid-song.
static GAPS: AtomicU64 = AtomicU64::new(0);

/// After a gap the sound waits for this much before it goes on. It used to go
/// on with the first scrap that came in and ran dry again at once: one slow
/// moment was heard as two or three stops.
const ENOUGH: usize = RATE as usize * CHANNELS;
/// But no longer than this once some sound is there: a slow trickle, or the
/// last moment of a song, is played as it is.
const HOLD_MOST: u64 = RATE as u64 * 3 / 2;
/// Frames held back since the first sound after a gap came in.
static HELD: AtomicU64 = AtomicU64::new(0);
/// Silent frames in the gap going on, and in the last one that ended.
static DRY: AtomicU64 = AtomicU64::new(0);
static LAST_GAP: AtomicU64 = AtomicU64::new(0);

/// How long the last gap was silent.
pub fn last_gap_ms() -> u64 {
    LAST_GAP.load(Ordering::Relaxed) * 1000 / u64::from(RATE)
}

pub fn gaps() -> u64 {
    GAPS.load(Ordering::Relaxed)
}

/// Which of the two rings the song playing is written to.
static LIVE: AtomicUsize = AtomicUsize::new(0);

/// A ring's writing end, and which ring it belongs to.
struct Pen {
    side: usize,
    producer: HeapProd<f32>,
}

/// The reading ends: the song playing's, and the one before it fading out.
struct Heard {
    now: HeapCons<f32>,
    last: HeapCons<f32>,
    /// Frames the crossfade lasts, and how many are done. No fade: 0 of 0.
    fade: u64,
    faded: u64,
    /// Karaoke's song remover, only while it's on, and what it remembers for each ring.
    tap: Option<Arc<Tap>>,
    hands: [Hand; 2],
}

struct Ring {
    producer: Mutex<Option<Pen>>,
    spare: Mutex<Option<Pen>>,
    consumer: Mutex<Heard>,
}

fn ring() -> &'static Ring {
    static RING: OnceLock<Ring> = OnceLock::new();
    RING.get_or_init(|| {
        let (producer, now) = HeapRb::<f32>::new(RING_SAMPLES).split();
        let (spare, last) = HeapRb::<f32>::new(RING_SAMPLES).split();
        Ring {
            producer: Mutex::new(Some(Pen { side: 0, producer })),
            spare: Mutex::new(Some(Pen { side: 1, producer: spare })),
            consumer: Mutex::new(Heard { now, last, fade: 0, faded: 0, tap: None, hands: [Hand::default(); 2] }),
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
    if let Ok(mut heard) = ring().consumer.lock() {
        librespot_core::listening::add_unheard(heard.now.occupied_len() as u64);
        let live = live();
        remover::took(live, heard.now.clear(), true);
        remover::took(live ^ 1, heard.last.clear(), true);
        heard.hands = [Hand::default(); 2];
        (heard.fade, heard.faded) = (0, 0);
        PLAYED.store(0, Ordering::Relaxed);
        STARVING.store(false, Ordering::Relaxed);
    }
}

/// Instead of `flush` when the next song follows by itself: what is left of
/// this one fades out while the next fades in.
pub fn fade_over() {
    FLUSHES.fetch_add(1, Ordering::AcqRel);
    if let Ok(mut heard) = ring().consumer.lock() {
        let heard = &mut *heard;
        let next = live() ^ 1;
        remover::took(next, heard.last.clear(), true);
        heard.hands[next] = Hand::default();
        std::mem::swap(&mut heard.now, &mut heard.last);
        heard.fade = (heard.last.occupied_len() / CHANNELS) as u64;
        heard.faded = 0;
        LIVE.fetch_xor(1, Ordering::AcqRel);
        PLAYED.store(0, Ordering::Relaxed);
        STARVING.store(false, Ordering::Relaxed);
    }
}

/// The ring the song playing is in.
pub(crate) fn live() -> usize {
    LIVE.load(Ordering::Acquire)
}

/// Karaoke's song remover comes in or goes. What already waits is copied for it,
/// so it needn't wait for new sound; the audio thread misses a moment at most.
pub(crate) fn tap(new: Option<Arc<Tap>>) {
    let Ok(mut slot) = remover::TAP.lock() else { return };
    let old = {
        let Ok(mut heard) = ring().consumer.lock() else { return };
        if let Some(tap) = &new {
            let live = live();
            let (a, b) = heard.now.as_slices();
            let at = remover::READ[live].load(Ordering::Acquire);
            tap.wrote(live, at, a);
            tap.wrote(live, at + a.len() as u64, b);
        }
        heard.hands = [Hand::default(); 2];
        std::mem::replace(&mut heard.tap, new.clone())
    };
    *slot = new;
    drop(old);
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
        .map(|heard| (heard.now.occupied_len() / CHANNELS) as u64)
        .unwrap_or(0)
}

/// librespot's sink: the writing end of the ring.
pub struct RingSink {
    number: u64,
    producer: Option<Pen>,
}

impl RingSink {
    pub fn new() -> Self {
        Self {
            number: NEWEST.fetch_add(1, Ordering::AcqRel) + 1,
            producer: ring().producer.lock().ok().and_then(|mut p| p.take()),
        }
    }
}

impl RingSink {
    fn is_old(&self) -> bool {
        NEWEST.load(Ordering::Acquire) != self.number
    }

    /// Signing in again: the old player's sink may still be holding the ring,
    /// so wait a moment for it.
    fn take_ring(&mut self) {
        let since = std::time::Instant::now();
        while self.producer.is_none() && !self.is_old() && since.elapsed() < HAND_OVER {
            self.producer = ring().producer.lock().ok().and_then(|mut p| p.take());
            if self.producer.is_none() {
                std::thread::sleep(Duration::from_millis(10));
            }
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
        if self.is_old() {
            return Ok(());
        }
        self.take_ring();
        let number = self.number;
        let Some(pen) = self.producer.as_mut() else {
            return Err(SinkError::NotConnected("the sound is already taken".into()));
        };
        let AudioPacket::Samples(samples) = packet else {
            return Ok(());
        };
        let samples = converter.f64_to_f32(&samples);
        let flushes = FLUSHES.load(Ordering::Acquire);
        // The old song's (or the old spot's) last sound, decoded after the
        // ring was emptied for the new one: heard as a blip, then counted as
        // a gap while the new song came in.
        if librespot_playback::player::move_waiting() {
            return Ok(());
        }
        // A crossfade began: this song goes in the other ring.
        if pen.side != LIVE.load(Ordering::Acquire) {
            if let Ok(mut spare) = ring().spare.lock() {
                if let Some(other) = spare.as_mut() {
                    std::mem::swap(pen, other);
                }
            }
        }
        let side = pen.side;
        let producer = &mut pen.producer;
        let mut rest: &[f32] = &samples;
        while !rest.is_empty() {
            // Before each try, not after: while this waited for room the ring
            // may have been emptied for another song.
            if NEWEST.load(Ordering::Acquire) != number || FLUSHES.load(Ordering::Acquire) != flushes {
                break;
            }
            let pushed = match remover::TAP.lock() {
                Ok(tap) => {
                    let pushed = producer.push_slice(rest);
                    remover::wrote(&tap, side, &rest[..pushed]);
                    pushed
                }
                Err(_) => producer.push_slice(rest),
            };
            rest = &rest[pushed..];
            if rest.is_empty() {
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
    let Ok(mut heard) = ring().consumer.try_lock() else {
        out.fill(0.0);
        return 0;
    };
    let heard = &mut *heard;
    let consumer = &mut heard.now;
    // Whole frames only, so left and right never swap.
    let mut ready = consumer.occupied_len() / CHANNELS * CHANNELS;
    if STARVING.load(Ordering::Relaxed) {
        if ready > 0 && ready < ENOUGH && HELD.load(Ordering::Relaxed) < HOLD_MOST {
            HELD.fetch_add(u64::from(frames), Ordering::Relaxed);
            ready = 0;
        }
        if ready == 0 {
            DRY.fetch_add(u64::from(frames), Ordering::Relaxed);
        }
    }
    let got = consumer.pop_slice(&mut out[..ready.min(wanted)]);
    out[got..].fill(0.0);
    let live = live();
    let at = remover::READ[live].load(Ordering::Relaxed);
    if let Some(tap) = &heard.tap {
        tap.take(live, at, &mut out[..got], &mut heard.hands[live]);
    }
    remover::took(live, got, false);
    let frames_got = (got / CHANNELS) as u32;
    soften(out, got, wanted, PLAYED.load(Ordering::Relaxed) > 0);
    if heard.fade > 0 {
        cross(out, heard);
    }
    crate::visual::keep(out);
    PLAYED.fetch_add(u64::from(frames_got), Ordering::Relaxed);
    frames_got
}

/// The song before fades out under `out`, which fades in: at equal power, so
/// it doesn't dip halfway.
fn cross(out: &mut [f32], heard: &mut Heard) {
    let mut old = [0.0f32; 512];
    for part in out.chunks_mut(old.len()) {
        let got = heard.last.pop_slice(&mut old[..part.len()]);
        let side = live() ^ 1;
        let at = remover::READ[side].load(Ordering::Relaxed);
        if let Some(tap) = &heard.tap {
            tap.take(side, at, &mut old[..got], &mut heard.hands[side]);
        }
        remover::took(side, got, false);
        old[got..].fill(0.0);
        for (frame, was) in part.chunks_mut(CHANNELS).zip(old.chunks(CHANNELS)) {
            let way = (heard.faded as f32 / heard.fade as f32).min(1.0) * std::f32::consts::FRAC_PI_2;
            let (rising, falling) = (way.sin(), way.cos());
            for (new, was) in frame.iter_mut().zip(was) {
                *new = rounded(*new * rising + *was * falling);
            }
            heard.faded += 1;
        }
    }
    if heard.faded >= heard.fade {
        (heard.fade, heard.faded) = (0, 0);
    }
}

/// Two loud songs together can go past full: eased under it, not cut off.
fn rounded(x: f32) -> f32 {
    const KNEE: f32 = 0.85;
    let over = x.abs() - KNEE;
    if over <= 0.0 { x } else { x.signum() * (KNEE + (1.0 - KNEE) * (over / (1.0 - KNEE)).tanh()) }
}

/// Fades out into a gap and back in after it, and counts the gap.
fn soften(out: &mut [f32], got: usize, wanted: usize, had_sound: bool) {
    let frames = got / CHANNELS;
    if STARVING.load(Ordering::Relaxed) && frames > 0 {
        // The sound is back: count the gap and ease in.
        STARVING.store(false, Ordering::Relaxed);
        LAST_GAP.store(DRY.load(Ordering::Relaxed), Ordering::Relaxed);
        GAPS.fetch_add(1, Ordering::Relaxed);
        fade(out, frames, true);
    }
    if got < wanted && had_sound && !STARVING.load(Ordering::Relaxed) {
        // Ran dry: ease out what there is instead of cutting off.
        STARVING.store(true, Ordering::Relaxed);
        HELD.store(0, Ordering::Relaxed);
        DRY.store(((wanted - got) / CHANNELS) as u64, Ordering::Relaxed);
        fade(out, frames, false);
    }
}

fn fade(out: &mut [f32], frames: usize, rising: bool) {
    let n = frames.min(FADE_FRAMES);
    if n == 0 {
        return;
    }
    let start = if rising { 0 } else { frames - n };
    for i in 0..n {
        let level = if rising { i as f32 / n as f32 } else { 1.0 - (i + 1) as f32 / n as f32 };
        let frame = start + i;
        out[frame * CHANNELS] *= level;
        out[frame * CHANNELS + 1] *= level;
    }
}

/// Lets a waiting write give up, when the player stops.
pub fn stop_waiting() {
    NEWEST.fetch_add(1, Ordering::AcqRel);
}

/// Tests that use the one ring take turns.
#[cfg(test)]
pub(crate) static TURN: Mutex<()> = Mutex::new(());

#[cfg(test)]
mod tests {
    use super::*;

    fn render(frames: u32) -> Vec<f32> {
        let mut out = vec![9.0f32; frames as usize * CHANNELS];
        unsafe { spotifast_render(out.as_mut_ptr(), frames) };
        out
    }

    fn put(pen: &mut Pen, samples: &[f32]) {
        pen.producer.push_slice(samples);
        remover::wrote(&None, pen.side, samples);
    }

    /// A gap eases out and back in over 10 ms instead of a click.
    #[test]
    fn gaps_fade_out_and_back_in() {
        let mut out = vec![1.0f32; 1000 * CHANNELS];
        fade(&mut out, 1000, false);
        assert_eq!(out[0], 1.0, "the sound before the fade is untouched");
        assert_eq!(out[999 * CHANNELS], 0.0, "the last frame before the gap is silent");
        let mut back = vec![1.0f32; 1000 * CHANNELS];
        fade(&mut back, 1000, true);
        assert_eq!(back[0], 0.0, "the sound comes back from silence");
        assert!(back[220 * CHANNELS] > 0.4 && back[220 * CHANNELS] < 0.6, "halfway in at 5 ms");
        assert_eq!(back[500 * CHANNELS], 1.0, "full after 10 ms");
    }

    /// The player waits for room with the old song's last packet in hand, which
    /// is where it nearly always is mid-song. A pick empties the ring: that
    /// packet used to go in first, a blip of the old song and then a "gap"
    /// until the new one came (51 of build 225's 61 gaps).
    #[test]
    fn what_waited_for_room_is_dropped_by_a_pick() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut sink = RingSink::new();
        let mut converter = Converter::new(None);
        let gaps_before = gaps();
        // At different moments: the writer looks for room every 10 ms.
        for moment in 0..30u64 {
            flush();
            sink.write(AudioPacket::Samples(vec![0.5; RING_SAMPLES]), &mut converter).unwrap();
            let waiting = std::thread::spawn(move || {
                sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut Converter::new(None)).unwrap();
                sink
            });
            let since = std::time::Instant::now();
            while since.elapsed() < Duration::from_micros(20_000 + moment * 700) {
                std::hint::spin_loop();
            }
            assert!(!waiting.is_finished(), "there was room after all");
            flush();
            sink = waiting.join().unwrap();
            assert_eq!(queued_frames(), 0, "the old song's last packet went in ahead of the new song");
            render(500);
            render(500);
            sink.write(AudioPacket::Samples(vec![0.25; 2000]), &mut converter).unwrap();
            assert_eq!(render(500)[0], 0.25, "the new song waited, as if after a gap");
        }
        assert_eq!(gaps(), gaps_before);
        flush();
    }

    /// Sound that comes back in scraps is one gap, not several; a last scrap
    /// that nothing follows is still heard, and a skip never waits.
    #[test]
    fn sound_back_in_scraps_is_one_gap() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut sink = RingSink::new();
        let mut converter = Converter::new(None);
        flush();
        let before = gaps();
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        render(500);
        render(2000);
        for _ in 0..10 {
            sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
            assert!(render(2000).iter().all(|x| *x == 0.0), "went on with a scrap");
        }
        assert_eq!(gaps(), before, "the gap isn't over yet");
        sink.write(AudioPacket::Samples(vec![0.5; ENOUGH]), &mut converter).unwrap();
        assert_eq!(render(2000)[3000], 0.5, "enough is there and it still waits");
        assert_eq!(gaps(), before + 1);
        assert_eq!(last_gap_ms(), 21_500 * 1000 / u64::from(RATE));
        flush();
        // The last moment of a song.
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        render(500);
        render(2000);
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        let mut waited = 0;
        while render(1000)[1500] == 0.0 {
            waited += 1000;
            assert!(waited <= HOLD_MOST + 1000, "the song's end was never heard");
        }
        flush();
        // A skip in the middle of a gap.
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        render(500);
        render(2000);
        flush();
        sink.write(AudioPacket::Samples(vec![0.25; 2000]), &mut converter).unwrap();
        assert_eq!(render(500)[0], 0.25, "the next song waited");
        flush();
    }

    /// The ending of one song under the start of the next: no dip, no gap, never
    /// past full, and the position is the new song's.
    #[test]
    fn songs_cross_without_a_dip_or_a_gap() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut sink = RingSink::new();
        let mut converter = Converter::new(None);
        flush();
        // Twice, so each ring takes a turn at being the one that fades.
        for _ in 0..2 {
            let gaps_before = gaps();
            sink.write(AudioPacket::Samples(vec![0.5; 8000]), &mut converter).unwrap();
            render(1000);
            fade_over();
            assert_eq!(played_frames(), 0, "the position is still the old song's");
            assert_eq!(queued_frames(), 0, "the old song's ending counts as the new song's sound");
            sink.write(AudioPacket::Samples(vec![0.5; 12000]), &mut converter).unwrap();
            let out = render(3000);
            assert!((out[0] - 0.5).abs() < 0.01, "starts as the old song was: {}", out[0]);
            assert!(out.iter().all(|x| *x > 0.49 && *x <= 1.0), "a dip or too loud");
            assert_eq!(render(1000)[500], 0.5, "the new song alone after the fade");
            assert_eq!(played_frames(), 4000);
            assert_eq!(gaps(), gaps_before);
            flush();
        }
    }

    /// The next song is late: the ending still fades out, and the new song
    /// comes in by itself. A skip during a crossfade ends it at once.
    #[test]
    fn a_late_song_or_a_skip_during_a_crossfade() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut sink = RingSink::new();
        let mut converter = Converter::new(None);
        flush();
        sink.write(AudioPacket::Samples(vec![0.5; 4000]), &mut converter).unwrap();
        fade_over();
        let out = render(3000);
        assert!(out[200] > 0.45 && out[3998].abs() < 0.01, "the ending didn't fade out");
        assert_eq!(out[5000], 0.0);
        sink.write(AudioPacket::Samples(vec![0.25; 2000]), &mut converter).unwrap();
        assert_eq!(render(500)[2], 0.25);
        fade_over();
        flush();
        assert!(render(500).iter().all(|x| *x == 0.0), "the old song was heard after a skip");
        sink.write(AudioPacket::Samples(vec![0.25; 2000]), &mut converter).unwrap();
        assert_eq!(render(500)[0], 0.25, "a song after a skip fades in");
        flush();
    }

    #[test]
    fn loud_songs_together_stay_under_full() {
        for x in [0.0f32, 0.3, 0.85, 1.0, 1.42, -1.42] {
            assert!(rounded(x).abs() <= 1.0);
        }
        assert_eq!(rounded(-0.8), -0.8);
        assert!(rounded(1.4) > rounded(1.0));
    }

    /// The ring holds ten seconds, so a few seconds' hold-up doesn't empty it.
    #[test]
    fn the_ring_holds_ten_seconds() {
        assert_eq!(RING_SAMPLES, RATE as usize * CHANNELS * 10);
    }

    /// What the old song still decodes after a pick is dropped: heard, it was a
    /// blip, and its end was counted as a gap.
    #[test]
    fn the_old_songs_last_sound_is_dropped_after_a_pick() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut sink = RingSink::new();
        let mut converter = Converter::new(None);
        let gaps_before = gaps();
        flush();
        librespot_playback::player::move_asked();
        flush();
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        assert_eq!(queued_frames(), 0, "the old song's sound came after the pick");
        render(500);
        render(500);
        assert_eq!(gaps(), gaps_before);
        assert_eq!(played_frames(), 0);
        librespot_playback::player::move_taken();
        sink.write(AudioPacket::Samples(vec![0.5; 2000]), &mut converter).unwrap();
        assert_eq!(queued_frames(), 1000, "the new song's sound was dropped too");
        flush();
    }

    /// Signing in again makes a new player before the old one is gone: the new
    /// one waits for the ring instead of failing (which paused the song).
    #[test]
    fn a_new_player_waits_for_the_ring() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let old = RingSink::new();
        assert!(old.producer.is_some());
        let mut new = RingSink::new();
        assert!(old.is_old() && new.producer.is_none());
        std::thread::spawn(move || {
            std::thread::sleep(Duration::from_millis(100));
            drop(old);
        });
        new.take_ring();
        assert!(new.producer.is_some());
    }

    /// A new song's start, decoded before iOS asks for sound again, is heard
    /// from its very first sample (it used to be thrown away with the old song).
    #[test]
    fn a_new_song_starts_at_its_first_sample() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        let mut producer = ring().producer.lock().unwrap().take().unwrap();
        LIVE.store(producer.side, Ordering::Release);
        // The old song, still waiting in the ring.
        put(&mut producer, &vec![0.5f32; 4000]);
        // Skip: flush, then the new song is decoded at once (preloaded).
        assert_eq!(producer.side, LIVE.load(Ordering::Acquire));
        flush();
        let new_song: Vec<f32> = (1..=2000).map(|i| i as f32).collect();
        put(&mut producer, &new_song);
        // Only now does iOS ask for sound.
        let out = render(1000);
        assert_eq!(&out[..], &new_song[..], "the new song's start was lost or mixed with the old one");
        assert_eq!(played_frames(), 1000);
        // A seek works the same way.
        put(&mut producer, &vec![0.25f32; 2000]);
        flush();
        put(&mut producer, &[7.0, 7.0, 8.0, 8.0]);
        let out = render(2);
        assert_eq!(out, vec![7.0, 7.0, 8.0, 8.0], "a seek lost the sound at the new spot");
        *ring().producer.lock().unwrap() = Some(producer);
    }
}
