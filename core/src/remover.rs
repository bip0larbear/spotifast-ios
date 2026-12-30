//! Karaoke's song remover, the part in the engine. A model on the Swift side
//! (`Sources/SongCut.swift`) works out the voice in the song seconds before it is
//! heard, from the sound that already waits in the ring (`audio.rs`). Here the
//! song is copied out for it, its voices are kept until their moment comes, and
//! iOS's audio thread takes them away from the song. That adds no delay, and
//! where a voice isn't ready yet (the first moment after a skip) the song is
//! heard as it is: it never waits.
//!
//! Every sample has a number that only goes up, one count for each of the two
//! rings, so both sides mean the same moment without a lock.

use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use crate::audio::{CHANNELS, RATE};

/// Kept of the song and its voice: the ring's ten seconds, and some of what was
/// heard before, which the model listens back to.
const KEPT: usize = RATE as usize * CHANNELS * 16;
const SECOND: u64 = RATE as u64 * CHANNELS as u64;
/// Worked out at a time. More is easier on the battery, and needs more sound ahead.
const STEP: u64 = SECOND * 3;
/// Enough for the first piece after a skip.
const FIRST: u64 = SECOND * 6 / 10;
/// The model hears this much of what comes after a piece, or up to a second when it's there.
const FUTURE: u64 = SECOND / 4;
/// Nearer than this to what is heard, a small piece is better than a late one.
const HURRY: u64 = SECOND * 3 / 2;
/// The pieces run into each other over this many frames, and voices come and go over it.
const BLEND: u64 = 1_024;

/// For each ring: samples written, samples taken out, and where the sound now in it begins.
pub static WRITTEN: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];
pub static READ: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];
pub static START: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];
/// How much of the voice stays, as a float's bits.
static LEVEL: AtomicU32 = AtomicU32::new(0);
/// Frames heard with the voice still in them.
static MISSED: AtomicU64 = AtomicU64::new(0);
/// The same, one stretch at a time: the one now, the longest, and how many.
static STRETCH: AtomicU64 = AtomicU64::new(0);
static LONGEST: AtomicU64 = AtomicU64::new(0);
static TIMES: AtomicU64 = AtomicU64::new(0);

/// The writer holds this while it writes, so nothing slips by when it is put in.
pub static TAP: Mutex<Option<Arc<Tap>>> = Mutex::new(None);

struct Side {
    song: Vec<AtomicU32>,
    voice: Vec<AtomicU32>,
    /// The song is here from this sample on.
    began: AtomicU64,
    /// The voice is known from here to there, and roughly for a moment more.
    from: AtomicU64,
    ready: AtomicU64,
    tail: AtomicU64,
}

pub struct Tap {
    sides: [Side; 2],
    /// Since when nothing new came, and up to where.
    still: Mutex<(u64, Instant)>,
}

/// What the audio thread remembers from one call to the next.
#[derive(Clone, Copy, Default)]
pub struct Hand {
    /// 0: the song as it is, 1: the voice is taken out.
    have: f32,
    stays: f32,
}

/// A piece of work: this ring, from this sample, so many samples.
#[repr(C)]
#[derive(Clone, Copy, Default, Debug)]
pub struct Piece {
    pub at: u64,
    pub side: u32,
    pub step: u32,
    /// Where the piece begins in the window, in frames.
    pub past: u32,
}

fn zeros() -> Vec<AtomicU32> {
    (0..KEPT).map(|_| AtomicU32::new(0)).collect()
}
fn slot(at: u64) -> usize {
    (at % KEPT as u64) as usize
}
fn get(x: &[AtomicU32], at: u64) -> f32 {
    f32::from_bits(x[slot(at)].load(Ordering::Relaxed))
}

impl Tap {
    pub fn new() -> Self {
        let side = |n: usize| {
            let at = AtomicU64::new(READ[n].load(Ordering::Acquire));
            let same = || AtomicU64::new(at.load(Ordering::Relaxed));
            Side { song: zeros(), voice: zeros(), from: same(), ready: same(), tail: same(), began: at }
        };
        Tap { sides: [side(0), side(1)], still: Mutex::new((0, Instant::now())) }
    }

    /// The song, as it goes into ring `side` at sample `at`.
    pub fn wrote(&self, side: usize, at: u64, samples: &[f32]) {
        let song = &self.sides[side].song;
        for (i, x) in samples.iter().enumerate() {
            song[slot(at + i as u64)].store(x.to_bits(), Ordering::Relaxed);
        }
    }

    /// The next piece to work out, with its window of song; none when all that is there is done.
    fn next(&self, live: usize, left: &mut [f32], right: &mut [f32]) -> Option<Piece> {
        let it = &self.sides[live];
        let (read, start) = (READ[live].load(Ordering::Acquire), START[live].load(Ordering::Acquire));
        let written = WRITTEN[live].load(Ordering::Acquire);
        let mut at = it.ready.load(Ordering::Acquire);
        let least = read.max(start).max(it.began.load(Ordering::Relaxed));
        if at < least {
            // A skip, or too late: from here on.
            at = least;
            it.from.store(at, Ordering::Release);
            it.tail.store(at, Ordering::Relaxed);
            it.ready.store(at, Ordering::Release);
        }
        let there = written.saturating_sub(at);
        let stuck = {
            let mut still = self.still.lock().ok()?;
            if still.0 != written {
                *still = (written, Instant::now());
            }
            still.1.elapsed() > Duration::from_millis(300)
        };
        let hurry = at - read < HURRY;
        let room = there.saturating_sub(FUTURE);
        let step = if room >= if hurry { FIRST } else { STEP } {
            room.min(STEP)
        } else if stuck && hurry && there > 0 {
            // The end of the music: nothing follows to listen to.
            there.min(STEP)
        } else {
            return None;
        };
        let window = left.len() as u64;
        let after = (there - step).min(SECOND) / 2;
        let past = window.checked_sub(step / 2 + after)?;
        let known = start.max(it.began.load(Ordering::Relaxed)).max(written.saturating_sub(KEPT as u64));
        for i in 0..window {
            let place = (at + i * 2).checked_sub(past * 2).filter(|p| *p >= known && *p < written);
            left[i as usize] = place.map_or(0.0, |p| get(&it.song, p));
            right[i as usize] = place.map_or(0.0, |p| get(&it.song, p + 1));
        }
        Some(Piece { at, side: live as u32, step: step as u32, past: past as u32 })
    }

    /// The voices of a window, for the piece in it.
    fn done(&self, piece: Piece, left: &[f32], right: &[f32]) {
        let it = &self.sides[piece.side as usize & 1];
        let (at, step, past) = (piece.at, u64::from(piece.step), piece.past as usize);
        // A skip meanwhile: that sound is gone.
        if START[piece.side as usize & 1].load(Ordering::Acquire) > at || it.ready.load(Ordering::Acquire) != at {
            return;
        }
        let tail = it.tail.load(Ordering::Relaxed);
        let frames = (step / 2 + BLEND).min((left.len() - past) as u64);
        for i in 0..frames {
            let place = at + i * 2;
            for (side, x) in [left, right].into_iter().enumerate() {
                let mut new = x[past + i as usize];
                if !new.is_finite() {
                    new = 0.0;
                }
                let place = place + side as u64;
                if i < BLEND && place < tail {
                    let way = i as f32 / BLEND as f32;
                    new = get(&it.voice, place) * (1.0 - way) + new * way;
                }
                it.voice[slot(place)].store(new.to_bits(), Ordering::Relaxed);
            }
        }
        it.tail.store(at + frames * 2, Ordering::Relaxed);
        it.ready.store(at + step, Ordering::Release);
    }

    /// Takes the voice out of what ring `side` hands to iOS, from sample `at`. On the audio thread.
    pub fn take(&self, side: usize, at: u64, out: &mut [f32], hand: &mut Hand) {
        let it = &self.sides[side];
        let (from, ready) = (it.from.load(Ordering::Acquire), it.ready.load(Ordering::Acquire));
        let level = f32::from_bits(LEVEL.load(Ordering::Relaxed)).clamp(0.0, 1.0).powf(1.6);
        let mut missed = 0;
        let mut stretch = STRETCH.load(Ordering::Relaxed);
        for (i, frame) in out.chunks_mut(CHANNELS).enumerate() {
            let place = at + (i * CHANNELS) as u64;
            let known = place >= from && place < ready;
            // Let go of a little before it ends, softly.
            let goal = if known && place + BLEND * 2 < ready { 1.0 } else { 0.0 };
            let most = 1.0 / BLEND as f32;
            if hand.have == 0.0 {
                hand.stays = level;
            }
            hand.have += (goal - hand.have).clamp(-most, most);
            hand.stays += (level - hand.stays) * 0.002;
            if hand.have < 0.5 {
                missed += 1;
                stretch += 1;
                if stretch == 1 {
                    TIMES.fetch_add(1, Ordering::Relaxed);
                }
                LONGEST.fetch_max(stretch, Ordering::Relaxed);
            } else {
                stretch = 0;
            }
            if known {
                for (n, x) in frame.iter_mut().enumerate() {
                    *x -= hand.have * (1.0 - hand.stays) * get(&it.voice, place + n as u64);
                }
            }
        }
        MISSED.fetch_add(missed, Ordering::Relaxed);
        STRETCH.store(stretch, Ordering::Relaxed);
    }

    /// The voice is known where the song is being heard.
    fn here(&self, live: usize) -> bool {
        let it = &self.sides[live];
        let read = READ[live].load(Ordering::Acquire);
        read >= it.from.load(Ordering::Acquire) && read + BLEND * 2 < it.ready.load(Ordering::Acquire)
    }
}

// For Swift. None of these is called on the audio thread.

fn tap() -> Option<Arc<Tap>> {
    TAP.lock().ok()?.clone()
}

/// Puts the remover in the sound's way, or takes it out.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_on(on: bool) {
    crate::audio::tap(on.then(|| Arc::new(Tap::new())));
    for count in [&MISSED, &STRETCH, &LONGEST, &TIMES] {
        count.store(0, Ordering::Relaxed);
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_level(level: f32) {
    LEVEL.store(if level.is_finite() { level } else { 1.0 }.to_bits(), Ordering::Relaxed);
}

/// The next window to work on; false when there is nothing to do yet.
///
/// # Safety
/// `left` and `right` have `window` floats; `piece` is writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_voice_next(left: *mut f32, right: *mut f32, window: u32, piece: *mut Piece) -> bool {
    if left.is_null() || right.is_null() || piece.is_null() {
        return false;
    }
    let (l, r) = unsafe { (std::slice::from_raw_parts_mut(left, window as usize), std::slice::from_raw_parts_mut(right, window as usize)) };
    match tap().and_then(|t| t.next(crate::audio::live(), l, r)) {
        Some(next) => {
            unsafe { *piece = next };
            true
        }
        None => false,
    }
}

/// # Safety
/// `left` and `right` have `window` floats, as many as `spotifast_voice_next` was given.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_voice_done(piece: Piece, left: *const f32, right: *const f32, window: u32) {
    if left.is_null() || right.is_null() || piece.past > window {
        return;
    }
    let (l, r) = unsafe { (std::slice::from_raw_parts(left, window as usize), std::slice::from_raw_parts(right, window as usize)) };
    if let Some(tap) = tap() {
        tap.done(piece, l, r);
    }
}

/// The song is heard without its voice right now.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_here() -> bool {
    tap().is_some_and(|t| t.here(crate::audio::live()))
}

/// How long the voice was heard because it wasn't worked out yet, in milliseconds.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_missed() -> u64 {
    MISSED.load(Ordering::Relaxed) * 1000 / u64::from(RATE)
}

/// The longest of those moments, in milliseconds.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_longest() -> u64 {
    LONGEST.load(Ordering::Relaxed) * 1000 / u64::from(RATE)
}

/// How many there were.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_voice_times() -> u64 {
    TIMES.load(Ordering::Relaxed)
}

/// Which ring is which, for `audio.rs`.
pub fn wrote(tap: &Option<Arc<Tap>>, side: usize, samples: &[f32]) {
    let at = WRITTEN[side].load(Ordering::Relaxed);
    if let Some(tap) = tap {
        tap.wrote(side, at, samples);
    }
    WRITTEN[side].store(at + samples.len() as u64, Ordering::Release);
}

/// `count` samples of ring `side` are gone; `new`: another sound begins there.
pub fn took(side: usize, count: usize, new: bool) {
    let now = READ[side].fetch_add(count as u64, Ordering::AcqRel) + count as u64;
    if new {
        START[side].store(now, Ordering::Release);
    }
}


#[cfg(test)]
mod tests {
    use super::*;
    use crate::audio::{RingSink, TURN, fade_over, flush, gaps, spotifast_render};
    use librespot_playback::audio_backend::Sink;
    use librespot_playback::convert::Converter;
    use librespot_playback::decoder::AudioPacket;

    const WINDOW: usize = 1_024 * 255;

    /// The music goes up and down slowly, the voice is any number that is told from it.
    fn music(i: usize) -> f32 {
        (i as f32 * 0.01).sin() * 0.2
    }
    fn voice(i: usize) -> f32 {
        (i as f32 * 0.071).sin() * 0.3
    }
    /// Seconds of a song from frame `from` on; right is half of left.
    fn song(from: usize, frames: usize) -> AudioPacket {
        AudioPacket::Samples((from..from + frames).flat_map(|i| [1.0, 0.5].map(|s| f64::from((music(i) + voice(i)) * s))).collect())
    }
    fn heard(frames: usize) -> Vec<f32> {
        let mut all = vec![];
        while all.len() < frames * 2 {
            let mut out = vec![0.0f32; 1_024];
            unsafe { spotifast_render(out.as_mut_ptr(), 512) };
            all.extend(out);
        }
        all
    }
    /// Works like the model, all that can be worked out now: it finds the frame it's
    /// at by where the piece is, and is `off` by a little at the window's edges.
    fn work(zero: u64, first: usize) -> Vec<Piece> {
        let mut did = vec![];
        let (mut l, mut r) = (vec![0.0; WINDOW], vec![0.0; WINDOW]);
        let mut piece = Piece::default();
        while unsafe { spotifast_voice_next(l.as_mut_ptr(), r.as_mut_ptr(), WINDOW as u32, &mut piece) } {
            let at = first + ((piece.at - zero) / 2) as usize;
            for i in 0..piece.step as usize / 2 {
                let (x, i) = (l[piece.past as usize + i], at + i);
                assert!((x - music(i) - voice(i)).abs() < 1e-5, "the window holds another moment: frame {i}");
            }
            let v = |i: usize| (at + i).checked_sub(piece.past as usize).map_or(0.0, voice);
            let vl: Vec<f32> = (0..WINDOW).map(v).collect();
            let vr: Vec<f32> = vl.iter().map(|x| x * 0.5).collect();
            unsafe { spotifast_voice_done(piece, vl.as_ptr(), vr.as_ptr(), WINDOW as u32) };
            did.push(piece);
        }
        did
    }
    fn write(sink: &mut RingSink, packet: AudioPacket) {
        sink.write(packet, &mut Converter::new(None)).unwrap();
    }
    fn start() -> (std::sync::MutexGuard<'static, ()>, RingSink) {
        let turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        flush();
        spotifast_voice_level(0.0);
        (turn, RingSink::new())
    }
    fn worst(out: &[f32], first: usize, right: impl Fn(usize) -> f32) -> f32 {
        out.chunks(2).enumerate().map(|(i, f)| (f[0] - right(first + i)).abs().max((f[1] - right(first + i) * 0.5).abs())).fold(0.0, f32::max)
    }

    /// Turned on in the middle of a song it works on what already waits, and what is
    /// heard is the music alone, over the seams of the pieces too; off, it's the song.
    #[test]
    fn the_voice_goes_and_comes_back() {
        let (_turn, mut sink) = start();
        write(&mut sink, song(0, 400_000));
        heard(5_120);
        let gaps_before = gaps();
        spotifast_voice_on(true);
        assert!(!spotifast_voice_here());
        let live = crate::audio::live();
        let zero = READ[live].load(Ordering::Relaxed);
        let did = work(zero, 5_120);
        assert!(did.len() > 1 && did[0].at == zero && did.windows(2).all(|w| w[1].at == w[0].at + u64::from(w[0].step)), "{did:?}");
        assert!(spotifast_voice_here());
        let out = heard(5_120);
        assert!((out[0] - music(5_120) - voice(5_120)).abs() < 1e-3, "it comes in with a click");
        let out = heard(200_192);
        assert!(worst(&out, 10_240, music) < 1e-3, "{}", worst(&out, 10_240, music));
        assert!(spotifast_voice_missed() < 60, "{}", spotifast_voice_missed());
        assert!(spotifast_voice_longest() <= spotifast_voice_missed());
        assert_eq!(spotifast_voice_times() > 0, spotifast_voice_longest() > 0);
        spotifast_voice_on(false);
        let out = heard(5_120);
        assert!(worst(&out, 210_432, |i| music(i) + voice(i)) < 1e-5);
        assert_eq!(gaps(), gaps_before);
        flush();
    }

    /// Half the slider leaves a part of the voice, all of it is the song itself.
    #[test]
    fn the_slider_is_how_much_stays() {
        let (_turn, mut sink) = start();
        for (level, stays) in [(1.0f32, 1.0f32), (0.5, 0.5f32.powf(1.6)), (0.0, 0.0), (f32::NAN, 1.0)] {
            flush();
            spotifast_voice_level(level);
            write(&mut sink, song(0, 100_000));
            spotifast_voice_on(true);
            work(READ[crate::audio::live()].load(Ordering::Relaxed), 0);
            heard(10_240);
            let out = heard(5_120);
            assert!(worst(&out, 10_240, |i| music(i) + voice(i) * stays) < 2e-3, "{level}");
        }
        spotifast_voice_on(false);
        flush();
    }

    /// A skip: the new song is heard at once, with its voice until that is worked
    /// out. Work on the old song that comes in late changes nothing.
    #[test]
    fn a_skip_never_waits_and_old_work_is_dropped() {
        let (_turn, mut sink) = start();
        spotifast_voice_on(true);
        write(&mut sink, song(0, 200_000));
        let (mut l, mut r) = (vec![0.0; WINDOW], vec![0.0; WINDOW]);
        let mut old = Piece::default();
        assert!(unsafe { spotifast_voice_next(l.as_mut_ptr(), r.as_mut_ptr(), WINDOW as u32, &mut old) });
        flush();
        write(&mut sink, song(7_000, 200_000));
        let zero = READ[crate::audio::live()].load(Ordering::Relaxed);
        let loud = vec![9.0f32; WINDOW];
        unsafe { spotifast_voice_done(old, loud.as_ptr(), loud.as_ptr(), WINDOW as u32) };
        let out = heard(5_120);
        assert!(worst(&out, 7_000, |i| music(i) + voice(i)) < 1e-5, "the skip waited or old work was heard");
        work(zero, 7_000);
        heard(5_120);
        assert!(worst(&heard(20_480), 17_240, music) < 1e-3);
        spotifast_voice_on(false);
        flush();
    }

    /// Too slow a phone hears the voice come back softly, never a jump, and the end
    /// of the music is worked out though nothing follows it.
    #[test]
    fn late_work_is_soft_and_the_end_is_done() {
        let (_turn, mut sink) = start();
        spotifast_voice_on(true);
        write(&mut sink, song(0, 200_000));
        let zero = READ[crate::audio::live()].load(Ordering::Relaxed);
        let (mut l, mut r) = (vec![0.0; WINDOW], vec![0.0; WINDOW]);
        let mut piece = Piece::default();
        assert!(unsafe { spotifast_voice_next(l.as_mut_ptr(), r.as_mut_ptr(), WINDOW as u32, &mut piece) });
        let v: Vec<f32> = (0..WINDOW).map(|i| i.checked_sub(piece.past as usize).map_or(0.0, voice)).collect();
        let half: Vec<f32> = v.iter().map(|x| x * 0.5).collect();
        unsafe { spotifast_voice_done(piece, v.as_ptr(), half.as_ptr(), WINDOW as u32) };
        let ends = piece.step as usize / 2;
        let out = heard(ends + 5_120);
        // No step bigger than the song's own.
        let jump = out.chunks(2).collect::<Vec<_>>().windows(2).map(|w| (w[1][0] - w[0][0]).abs()).fold(0.0, f32::max);
        assert!(jump < 0.03, "a click of {jump}");
        assert!(worst(&out[(ends + 1_024) * 2..], ends + 1_024, |i| music(i) + voice(i)) < 1e-5);
        let at = heard_so_far(zero);
        let mut did = work(zero, 0);
        std::thread::sleep(Duration::from_millis(350));
        did.extend(work(zero, 0));
        assert_eq!(did.last().map(|p| p.at + u64::from(p.step)), Some(zero + 400_000), "the end was left out: {did:?}");
        heard(5_120);
        assert!(worst(&heard(10_240), at + 5_120, music) < 1e-3);
        spotifast_voice_on(false);
        flush();
    }
    fn heard_so_far(zero: u64) -> usize {
        ((READ[crate::audio::live()].load(Ordering::Relaxed) - zero) / 2) as usize
    }

    /// In a crossfade the voices of both songs stay out.
    #[test]
    fn both_songs_of_a_crossfade_are_without_voices() {
        let (_turn, mut sink) = start();
        spotifast_voice_on(true);
        for _ in 0..2 {
            write(&mut sink, song(0, 150_000));
            work(READ[crate::audio::live()].load(Ordering::Relaxed), 0);
            heard(5_120);
            fade_over();
            write(&mut sink, song(0, 200_000));
            work(READ[crate::audio::live()].load(Ordering::Relaxed), 0);
            heard(5_120);
            // Equal power: at most the square root of two times the music.
            let out = heard(80_000);
            assert!(out.iter().all(|x| x.abs() < 0.2 * 1.42 + 0.002), "a voice in the crossfade");
            flush();
        }
        spotifast_voice_on(false);
    }
}
