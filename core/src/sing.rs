//! Sing's second step. iOS hands back the song less its guess of the voice, and
//! where the guess is off, thin bright scraps of the singer stay: a buzz. Here
//! that guess only says where the voice is; those places of the song itself are
//! turned down, smoothly over time and pitch, the high ones the most. What is
//! left of the singer is like someone behind a door.

use std::f32::consts::PI;

pub const SIZE: usize = 2048;
const HOP: usize = SIZE / 4;
const BINS: usize = SIZE / 2 + 1;
/// How much later the sound comes out, in samples.
pub const LATE: usize = SIZE;

/// How surely a place must be the music's to stay as it is.
const PUSH: f32 = 1.2;
/// How long a place stays turned down, and how fast it is (a frame's share kept).
const RELEASE: f32 = 0.75;
const ATTACK: f32 = 0.3;
/// What stays of the voice at the least, low and high.
const FLOOR_LOW: f32 = 0.14;
const FLOOR_HIGH: f32 = 0.015;
/// How much of what iOS made is in the sound; the rest is the song itself.
const OWN: f32 = 0.3;

struct Fft { turn: Vec<(f32, f32)>, order: Vec<usize> }
impl Fft {
    fn new() -> Self {
        let bits = SIZE.trailing_zeros();
        Fft { turn: (0..SIZE / 2).map(|i| { let a = -2.0 * PI * i as f32 / SIZE as f32; (a.cos(), a.sin()) }).collect(),
              order: (0..SIZE).map(|i| i.reverse_bits() >> (usize::BITS - bits)).collect() }
    }
    fn run(&self, re: &mut [f32], im: &mut [f32]) {
        for i in 0..SIZE { let j = self.order[i]; if i < j { re.swap(i, j); im.swap(i, j); } }
        let mut half = 1;
        while half < SIZE {
            let step = SIZE / 2 / half;
            for start in (0..SIZE).step_by(half * 2) {
                for k in 0..half {
                    let (c, s) = self.turn[k * step];
                    let (a, b) = (start + k, start + k + half);
                    let (x, y) = (re[b] * c - im[b] * s, re[b] * s + im[b] * c);
                    re[b] = re[a] - x; im[b] = im[a] - y; re[a] += x; im[a] += y;
                }
            }
            half *= 2;
        }
    }
}

/// The middle or the sides: the song, and what iOS left of it.
struct Way { song: Vec<f32>, rest: Vec<f32>, out: Vec<f32>, voice: Vec<f32>, music: Vec<f32>, gain: Vec<f32> }
impl Way { fn new() -> Self { Way { song: vec![0.0; SIZE], rest: vec![0.0; SIZE], out: vec![0.0; SIZE], voice: vec![0.0; BINS], music: vec![0.0; BINS], gain: vec![1.0; BINS] } } }

pub struct Softener {
    fft: Fft, window: Vec<f32>, ways: [Way; 2], at: usize,
    re: Vec<f32>, im: Vec<f32>, sums: Vec<f32>, sums2: Vec<f32>, level: f32,
    /// The song waits here for what iOS makes of it.
    wait: [Vec<f32>; 2],
    waiting: usize,
    /// For every place: how high it is (0 to 1), and how far its neighbours go.
    places: Vec<(f32, usize)>,
}

impl Softener {
    /// `late`: how many samples later iOS hands the sound on.
    pub fn new(late: usize) -> Self {
        let places = (0..BINS).map(|k| {
            let hz = k as f32 * 44_100.0 / SIZE as f32;
            (((hz / 300.0).max(1.0).ln() / 5f32.ln()).min(1.0), 1 + k / 50)
        }).collect();
        Softener { places, wait: [vec![0.0; late], vec![0.0; late]], waiting: 0, fft: Fft::new(), window: (0..SIZE).map(|i| (0.5 - 0.5 * (2.0 * PI * i as f32 / SIZE as f32).cos()).sqrt()).collect(),
                   ways: [Way::new(), Way::new()], at: 0, re: vec![0.0; SIZE], im: vec![0.0; SIZE], sums: vec![0.0; BINS + 1], sums2: vec![0.0; BINS + 1], level: 0.0 }
    }

    /// `song` as it went to iOS and `rest` as it came back; the sound to hear
    /// is written over `song`. `level`: how much of the voice stays, 0 to 1.
    pub fn run(&mut self, song: [&mut [f32]; 2], rest: [&[f32]; 2], level: f32) {
        let [left, right] = song;
        let late = self.wait[0].len();
        for i in 0..left.len() {
            let (mut l, mut r) = (left[i], right[i]);
            if late > 0 {
                std::mem::swap(&mut l, &mut self.wait[0][self.waiting]);
                std::mem::swap(&mut r, &mut self.wait[1][self.waiting]);
                self.waiting = (self.waiting + 1) % late;
            }
            let p = self.at;
            let middle = std::mem::take(&mut self.ways[0].out[p]);
            let side = std::mem::take(&mut self.ways[1].out[p]);
            self.ways[0].song[p] = (l + r) * 0.5;
            self.ways[1].song[p] = (l - r) * 0.5;
            self.ways[0].rest[p] = (rest[0][i] + rest[1][i]) * 0.5;
            self.ways[1].rest[p] = (rest[0][i] - rest[1][i]) * 0.5;
            left[i] = middle + side;
            right[i] = middle - side;
            self.at = (p + 1) % SIZE;
            if self.at % HOP == 0 {
                self.level = if level.is_finite() { level.clamp(0.0, 1.0) } else { 1.0 };
                self.frame(0);
                self.frame(1);
            }
        }
    }

    fn frame(&mut self, which: usize) {
        let way = &mut self.ways[which];
        // Two real sounds in one go: the song and what iOS left of it.
        for i in 0..SIZE { let p = (self.at + i) % SIZE; self.re[i] = way.song[p] * self.window[i]; self.im[i] = way.rest[p] * self.window[i]; }
        self.fft.run(&mut self.re, &mut self.im);
        self.sums[0] = 0.0; self.sums2[0] = 0.0;
        for k in 0..BINS {
            let n = (SIZE - k) % SIZE;
            let (xr, xi) = ((self.re[k] + self.re[n]) * 0.5, (self.im[k] - self.im[n]) * 0.5);
            let (rr, ri) = ((self.im[k] + self.im[n]) * 0.5, (self.re[n] - self.re[k]) * 0.5);
            let (vr, vi) = (xr - rr, xi - ri);
            let v = vr * vr + vi * vi; let m = rr * rr + ri * ri;
            // Comes up at once, goes slowly: a gain that flutters is a buzz itself.
            let a = if v > way.voice[k] { ATTACK } else { RELEASE };
            way.voice[k] = a * way.voice[k] + (1.0 - a) * v;
            way.music[k] = RELEASE * way.music[k] + (1.0 - RELEASE) * m;
            self.sums[k + 1] = self.sums[k] + way.voice[k];
            self.sums2[k + 1] = self.sums2[k] + way.music[k];
        }
        for k in 0..BINS {
            let (up, near) = self.places[k];
            let (a, b) = (k.saturating_sub(near), (k + near + 1).min(BINS));
            let v = (self.sums[b] - self.sums[a]).max(0.0);
            let m = (self.sums2[b] - self.sums2[a]).max(0.0);
            let keep = m / (m + PUSH * v + 1e-12);
            // The door: some of the low voice comes through, next to nothing
            // of the high, and halfway down the slider it is duller too.
            let floor = FLOOR_LOW * (1.0 - up) + FLOOR_HIGH * up;
            let left = floor + (1.0 - floor) * self.level.powf(0.9 + 0.7 * up);
            way.gain[k] = left + (1.0 - left) * keep;
        }
        for k in 0..BINS {
            let n = (SIZE - k) % SIZE;
            let (xr, xi) = ((self.re[k] + self.re[n]) * 0.5, (self.im[k] - self.im[n]) * 0.5);
            let (rr, ri) = ((self.im[k] + self.im[n]) * 0.5, (self.re[n] - self.re[k]) * 0.5);
            let g = way.gain[k];
            let own = OWN * (1.0 - self.level);
            let (yr, yi) = (g * ((1.0 - own) * xr + own * rr), g * ((1.0 - own) * xi + own * ri));
            // Kept apart from the reading: k and n are read together above.
            self.re[k] = yr; self.im[k] = yi;
            if n != k { self.re[n] = yr; self.im[n] = -yi; } else { self.im[k] = 0.0; }
        }
        // Back: the same turn with the parts swapped.
        self.fft.run(&mut self.im, &mut self.re);
        for i in 0..SIZE { let p = (self.at + i) % SIZE; way.out[p] += self.re[i] * self.window[i] * 0.5 / SIZE as f32; }
    }
}

// For Swift. Made away from the audio thread; `run` neither waits nor allocates.

#[unsafe(no_mangle)]
pub extern "C" fn spotifast_sing_new(late: u32) -> *mut Softener {
    Box::into_raw(Box::new(Softener::new(late.min(88_200) as usize)))
}

/// How many samples later than iOS's own this hands the sound on.
#[unsafe(no_mangle)]
pub extern "C" fn spotifast_sing_late() -> u32 {
    LATE as u32
}

/// # Safety
/// `it` comes from `spotifast_sing_new` and is in use nowhere else; every
/// sound has `frames` floats, and none is another's.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_sing_run(
    it: *mut Softener, left: *mut f32, right: *mut f32, rest_left: *const f32, rest_right: *const f32, frames: u32, level: f32,
) {
    if it.is_null() || left.is_null() || right.is_null() || rest_left.is_null() || rest_right.is_null() {
        return;
    }
    let n = frames as usize;
    unsafe {
        let song = [std::slice::from_raw_parts_mut(left, n), std::slice::from_raw_parts_mut(right, n)];
        let rest = [std::slice::from_raw_parts(rest_left, n), std::slice::from_raw_parts(rest_right, n)];
        (*it).run(song, rest, level);
    }
}

/// # Safety
/// `it` comes from `spotifast_sing_new` and isn't used again.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_sing_free(it: *mut Softener) {
    if !it.is_null() {
        drop(unsafe { Box::from_raw(it) });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const N: usize = 88_200;

    /// Low chords; a voice with many overtones that wavers.
    fn music(i: usize) -> f32 {
        let t = i as f32 / 44_100.0;
        [110.0, 165.0, 220.0].iter().map(|f| (2.0 * PI * f * t).sin() * 0.1).sum()
    }
    fn voice(i: usize) -> f32 {
        let t = i as f32 / 44_100.0;
        let turn = 2.0 * PI * 310.0 * t + 1.5 * (2.0 * PI * 5.0 * t).sin();
        (1..20).map(|h| (turn * h as f32).sin() * 0.12 / (h as f32).sqrt()).sum()
    }
    /// What iOS gives: the music with thin scraps of the voice, a quarter of
    /// it that comes and goes forty times a second.
    fn rest(i: usize) -> f32 {
        music(i) + if i / 551 % 2 == 0 { voice(i) * 0.25 } else { 0.0 }
    }
    fn soften(late: usize, level: f32) -> Vec<f32> {
        let mut it = Softener::new(late);
        let mut heard = vec![];
        // Pieces of any length, as iOS asks for them.
        let (mut at, mut piece) = (0, 371);
        while at < N {
            let n = piece.min(N - at);
            let mut l: Vec<f32> = (at..at + n).map(|i| music(i) + voice(i)).collect();
            let mut r = l.clone();
            let back: Vec<f32> = (at..at + n).map(|i| if i < late { 0.0 } else { rest(i - late) }).collect();
            it.run([&mut l, &mut r], [&back, &back], level);
            assert!(l.iter().zip(&r).all(|(a, b)| (a - b).abs() < 1e-5));
            heard.extend(l);
            at += n;
            piece = piece * 7 % 1021 + 1;
        }
        heard
    }
    /// How strong the sound is from 1.2 kHz up: twice less each time what was before.
    fn sharp(sound: impl Iterator<Item = f32>) -> f32 {
        let (mut a, mut b, mut last, mut last2, mut sum) = (0.0f32, 0.0f32, 0.0f32, 0.0f32, 0.0f32);
        for x in sound {
            a = 0.85 * (a + x - last);
            last = x;
            b = 0.85 * (b + a - last2);
            last2 = a;
            sum += b * b;
        }
        sum.sqrt()
    }

    #[test]
    fn the_whole_voice_is_the_song_itself() {
        let heard = soften(700, 1.0);
        for i in 10_000..N {
            let song = i - 700 - LATE;
            assert!((heard[i] - music(song) - voice(song)).abs() < 1e-3);
        }
    }

    #[test]
    fn scraps_of_the_voice_dont_buzz() {
        let heard = soften(700, 0.0);
        let (from, to) = (20_000, N);
        let now = sharp((from..to).map(|i| heard[i]));
        let before = sharp((from..to).map(|i| rest(i - 700 - LATE)));
        assert!(now < before * 0.3, "{now} of {before}");
        // The chords are still there.
        let kept: f32 = (from..to).map(|i| heard[i] * music(i - 700 - LATE)).sum::<f32>() / (from..to).map(|i| music(i - 700 - LATE).powi(2)).sum::<f32>();
        assert!(kept > 0.7 && kept < 1.2, "{kept}");
    }

    #[test]
    fn the_slider_goes_one_way() {
        let loud: Vec<f32> = [0.0, 0.25, 0.5, 0.75, 1.0].iter().map(|l| sharp(soften(0, *l)[20_000..].iter().copied())).collect();
        assert!(loud.windows(2).all(|w| w[0] < w[1]), "{loud:?}");
        assert!(soften(0, f32::NAN).iter().all(|x| x.is_finite()));
    }
}
