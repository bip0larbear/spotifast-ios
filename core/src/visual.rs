//! What the visualizers draw: the sound iOS is playing, kept for a moment.
//!
//! [`crate::audio::spotifast_render`] leaves a copy here while a visualizer is
//! on screen, from iOS's audio thread, so it neither waits nor allocates. The
//! app then asks what the speaker plays now, some sixty times a second.

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};

use crate::audio::{CHANNELS, RATE};

/// About a second and a half: twice the speed over slow Bluetooth fits.
const KEPT: usize = 1 << 16;
static SOUND: [AtomicU32; KEPT] = [const { AtomicU32::new(0) }; KEPT];
static HEAD: AtomicU64 = AtomicU64::new(0);
static WATCHED: AtomicBool = AtomicBool::new(false);

/// Samples in one spectrum: 46 ms, enough to tell bass notes apart.
const WINDOW: usize = 2048;
/// The lowest and highest band, as heard.
const LOW: f32 = 45.0;
const HIGH: f32 = 14_000.0;
/// Quieter than this many decibels is nothing, and the room above it.
const FLOOR: f32 = -62.0;
const SPAN: f32 = 52.0;
/// Music has less and less treble; this much an octave evens it out.
const TILT: f32 = 3.0;

/// Called by the audio thread with interleaved stereo.
pub fn keep(sound: &[f32]) {
    if !WATCHED.load(Ordering::Relaxed) {
        return;
    }
    let mut head = HEAD.load(Ordering::Relaxed);
    for frame in sound.chunks_exact(CHANNELS) {
        let mono = (frame[0] + frame[1]) * 0.5;
        SOUND[head as usize % KEPT].store(mono.to_bits(), Ordering::Relaxed);
        head += 1;
    }
    HEAD.store(head, Ordering::Release);
}

/// The `out.len()` samples that end `lag` before the newest; silence where there is none.
fn window(out: &mut [f32], lag: usize) {
    let head = HEAD.load(Ordering::Acquire) as usize;
    let lag = lag.min(KEPT - out.len());
    let end = head.saturating_sub(lag);
    let count = out.len();
    for (i, slot) in out.iter_mut().enumerate() {
        *slot = match (end + i).checked_sub(count) {
            Some(at) => f32::from_bits(SOUND[at % KEPT].load(Ordering::Relaxed)),
            None => 0.0,
        };
    }
}

/// An ordinary radix-2 transform, in place.
fn transform(re: &mut [f32], im: &mut [f32]) {
    let n = re.len();
    let mut j = 0;
    for i in 1..n {
        let mut bit = n >> 1;
        while j & bit != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j |= bit;
        if i < j {
            re.swap(i, j);
            im.swap(i, j);
        }
    }
    let mut size = 2;
    while size <= n {
        let step = -2.0 * std::f32::consts::PI / size as f32;
        for k in 0..size / 2 {
            let (s, c) = (step * k as f32).sin_cos();
            let mut a = k;
            while a < n {
                let b = a + size / 2;
                let (x, y) = (re[b] * c - im[b] * s, re[b] * s + im[b] * c);
                re[b] = re[a] - x;
                im[b] = im[a] - y;
                re[a] += x;
                im[a] += y;
                a += size;
            }
        }
        size *= 2;
    }
}

/// Bass to treble, each 0 to 1, at the pitch it's heard at.
fn spectrum(out: &mut [f32], lag: usize, speed: f32) {
    let mut re = [0.0f32; WINDOW];
    let mut im = [0.0f32; WINDOW];
    window(&mut re, lag);
    for (i, x) in re.iter_mut().enumerate() {
        *x *= 0.5 - 0.5 * (2.0 * std::f32::consts::PI * i as f32 / WINDOW as f32).cos();
    }
    transform(&mut re, &mut im);
    let loud = |bin: usize| re[bin].hypot(im[bin]) * 4.0 / WINDOW as f32;
    let bins = RATE as f32 / WINDOW as f32;
    let bands = out.len() as f32;
    let edge = |band: f32| LOW * (HIGH / LOW).powf(band / bands);
    for (band, level) in out.iter_mut().enumerate() {
        // A song played faster sounds higher: look for the note where it was.
        let from = edge(band as f32) / speed / bins;
        let to = edge(band as f32 + 1.0) / speed / bins;
        let middle = (from + to) / 2.0;
        // A low band is narrower than a bin: between the two beside it.
        let bin = (middle as usize).min(WINDOW / 2 - 2);
        let part = (middle - bin as f32).clamp(0.0, 1.0);
        let mut most = loud(bin) * (1.0 - part) + loud(bin + 1) * part;
        for bin in (from.ceil() as usize)..=(to as usize).min(WINDOW / 2 - 1) {
            most = most.max(loud(bin));
        }
        let heard = edge(band as f32 + 0.5);
        let decibels = 20.0 * most.max(1e-9).log10() + TILT * (heard / 1000.0).log2();
        *level = ((decibels - FLOOR) / SPAN).clamp(0.0, 1.0);
    }
}

/// The wave itself, -1 to 1, begun where it rises so it doesn't jump about.
fn wave(out: &mut [f32], lag: usize, speed: f32) {
    // 23 ms as heard.
    let shown = ((RATE as f32 * 0.023 * speed) as usize).clamp(out.len().min(256), 4096);
    let mut sound = vec![0.0f32; shown * 2];
    window(&mut sound, lag);
    let start = (1..shown).find(|&i| sound[i - 1] <= 0.0 && sound[i] > 0.0).unwrap_or(0);
    let count = out.len().max(2);
    for (i, slot) in out.iter_mut().enumerate() {
        let at = i as f32 * (shown - 1) as f32 / (count - 1) as f32;
        let (low, part) = (at as usize, at.fract());
        let a = sound[start + low];
        let b = sound[(start + low + 1).min(sound.len() - 1)];
        *slot = (a + (b - a) * part).clamp(-1.0, 1.0);
    }
}

/// While a visualizer is on screen; otherwise nothing is kept.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_watch(on: bool) {
    WATCHED.store(on, Ordering::Relaxed);
}

/// Fills `out` with the loudness of `bands` bands, `lag` frames back.
///
/// # Safety
/// `out` must point to `bands` writable floats.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_spectrum(out: *mut f32, bands: u32, lag: u32, speed: f32) {
    if !out.is_null() && bands > 0 {
        spectrum(unsafe { std::slice::from_raw_parts_mut(out, bands as usize) }, lag as usize, speed.clamp(0.25, 2.0));
    }
}

/// Fills `out` with `points` points of the wave, `lag` frames back.
///
/// # Safety
/// `out` must point to `points` writable floats.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_wave(out: *mut f32, points: u32, lag: u32, speed: f32) {
    if !out.is_null() && points > 0 {
        wave(unsafe { std::slice::from_raw_parts_mut(out, points as usize) }, lag as usize, speed.clamp(0.25, 2.0));
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    /// One store of sound for them all: they take turns.
    static TURN: Mutex<()> = Mutex::new(());
    const BANDS: usize = 48;

    fn play(hz: f32, volume: f32, frames: usize) {
        let sound: Vec<f32> = (0..frames)
            .flat_map(|i| {
                let x = (2.0 * std::f32::consts::PI * hz * i as f32 / RATE as f32).sin() * volume;
                [x, x]
            })
            .collect();
        spotifast_watch(true);
        keep(&sound);
    }

    fn loudest(speed: f32, lag: usize) -> (usize, f32) {
        let mut out = [0.0; BANDS];
        spectrum(&mut out, lag, speed);
        out.iter().copied().enumerate().max_by(|a, b| a.1.total_cmp(&b.1)).unwrap()
    }

    fn band(hz: f32) -> usize {
        (BANDS as f32 * (hz / LOW).ln() / (HIGH / LOW).ln()) as usize
    }

    #[test]
    fn a_note_lights_its_own_band() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        for hz in [110.0, 440.0, 1000.0, 5000.0] {
            play(hz, 0.5, 8192);
            let (at, level) = loudest(1.0, 0);
            assert!(at.abs_diff(band(hz)) <= 1, "{hz} Hz in band {at}, not {}", band(hz));
            assert!(level > 0.6, "{hz} Hz only {level}");
        }
    }

    /// Slowed and sped up songs sound lower and higher, and look it.
    #[test]
    fn the_speed_moves_the_note() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        play(1000.0, 0.5, 8192);
        for speed in [0.5, 0.85, 1.25, 2.0] {
            let (at, _) = loudest(speed, 0);
            assert!(at.abs_diff(band(1000.0 * speed)) <= 1, "{speed}x in band {at}");
        }
    }

    /// Bluetooth plays late: the picture waits for it.
    #[test]
    fn it_shows_what_is_heard_not_what_was_sent() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        play(200.0, 0.5, 10_000);
        play(4000.0, 0.5, 10_000);
        assert!(loudest(1.0, 0).0.abs_diff(band(4000.0)) <= 1);
        assert!(loudest(1.0, 11_000).0.abs_diff(band(200.0)) <= 1);
        // Further back than is kept: no crash.
        loudest(1.0, usize::MAX / 2);
    }

    #[test]
    fn silence_is_flat_and_nothing_is_kept_unwatched() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        play(0.0, 0.0, KEPT);
        assert_eq!(loudest(1.0, 0).1, 0.0);
        spotifast_watch(false);
        let before = HEAD.load(Ordering::Relaxed);
        keep(&[1.0; 512]);
        assert_eq!(HEAD.load(Ordering::Relaxed), before);
    }

    #[test]
    fn the_wave_starts_where_it_rises() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        for frames in [8000, 8037, 8111] {
            play(220.0, 0.8, frames);
            let mut out = [0.0; 160];
            wave(&mut out, 0, 1.0);
            assert!(out[0].abs() < 0.1 && out[4] > out[0], "starts at {}", out[0]);
            assert!(out.iter().copied().fold(0.0, f32::max) > 0.75);
        }
    }

    /// Sixty times a second on the main thread.
    #[test]
    fn a_picture_costs_little() {
        let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
        play(440.0, 0.5, 8192);
        let start = std::time::Instant::now();
        for _ in 0..100 {
            loudest(1.0, 0);
        }
        let each = start.elapsed().as_secs_f64() * 10.0;
        println!("one spectrum: {each:.3} ms");
        assert!(each < 5.0, "{each} ms");
    }
}
