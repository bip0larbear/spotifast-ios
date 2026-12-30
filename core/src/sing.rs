//! Sing's second step. iOS takes its guess of the voice out of the song. Where
//! the guess is off, scraps of the singer come and go: it buzzes and pumps like
//! the noise cancelling of a phone call. What is laid under it here is quiet and
//! always there: the singer without the body of the voice, thin and a little
//! nasal, and mostly heard from a small room, so they seem to stand far behind
//! the band. (Only dull, as it was at first, sounds like someone behind a door.)
//! The music is as full as iOS left it.

use std::f32::consts::PI;

const RATE: f32 = 44_100.0;
/// What stays of the voice as it is, with the slider all the way down.
const BED: f32 = 0.065;
/// The thin voice: straight to you, and by way of the room.
const NEAR: f32 = 0.12;
const ROOM: f32 = 0.25;
/// Under this is the voice's body, over that its air; between them its nose.
const BODY: f32 = 430.0;
const NOSE: f32 = 1_500.0;
const AIR: f32 = 3_400.0;
/// How long the room rings, in seconds: a room, not a hall.
const RING: f32 = 0.45;

/// One filter of the second order.
#[derive(Clone, Copy)]
struct Filter {
    b: [f32; 3],
    a: [f32; 2],
    z: [f32; 2],
}

impl Filter {
    fn made(b: [f32; 3], a: [f32; 3]) -> Self {
        Filter { b: b.map(|x| x / a[0]), a: [a[1] / a[0], a[2] / a[0]], z: [0.0; 2] }
    }
    fn above(hz: f32) -> Self {
        let (s, c) = (2.0 * PI * hz / RATE).sin_cos();
        let q = s / 1.414;
        Self::made([(1.0 + c) / 2.0, -1.0 - c, (1.0 + c) / 2.0], [1.0 + q, -2.0 * c, 1.0 - q])
    }
    fn below(hz: f32) -> Self {
        let (s, c) = (2.0 * PI * hz / RATE).sin_cos();
        let q = s / 1.414;
        Self::made([(1.0 - c) / 2.0, 1.0 - c, (1.0 - c) / 2.0], [1.0 + q, -2.0 * c, 1.0 - q])
    }
    /// Louder round `hz`, twice as loud there.
    fn lift(hz: f32) -> Self {
        let (s, c) = (2.0 * PI * hz / RATE).sin_cos();
        let (q, up) = (s / 1.8, std::f32::consts::SQRT_2);
        Self::made([1.0 + q * up, -2.0 * c, 1.0 - q * up], [1.0 + q / up, -2.0 * c, 1.0 - q / up])
    }
    fn run(&mut self, x: f32) -> f32 {
        let y = self.b[0] * x + self.z[0];
        self.z[0] = still(self.b[1] * x - self.a[0] * y + self.z[1]);
        self.z[1] = still(self.b[2] * x - self.a[1] * y);
        y
    }
}

/// Numbers too small to hear are slow to work with.
fn still(x: f32) -> f32 {
    if x.abs() < 1e-15 { 0.0 } else { x }
}

/// A line the sound waits in.
struct Line {
    kept: Vec<f32>,
    at: usize,
}

impl Line {
    fn new(long: usize) -> Self {
        Line { kept: vec![0.0; long], at: 0 }
    }
    fn last(&self) -> f32 {
        self.kept[self.at]
    }
    fn put(&mut self, x: f32) {
        self.kept[self.at] = still(x);
        self.at = if self.at + 1 == self.kept.len() { 0 } else { self.at + 1 };
    }
}

/// A small room: eight walls that hand the sound on to each other, each time
/// softer and duller. Other walls reach the left ear than the right.
struct Room {
    smear: [Line; 2],
    walls: [Line; 8],
    keep: [f32; 8],
    dull: [f32; 8],
}

impl Room {
    fn new() -> Self {
        let long = [787, 929, 1_117, 1_303, 1_499, 1_721, 1_949, 2_203];
        Room {
            smear: [Line::new(223), Line::new(557)],
            walls: long.map(Line::new),
            keep: long.map(|n| 10f32.powf(-3.0 * n as f32 / RATE / RING)),
            dull: [0.0; 8],
        }
    }
    fn run(&mut self, mut x: f32) -> [f32; 2] {
        for line in &mut self.smear {
            let old = line.last();
            let to = x - 0.6 * old;
            line.put(to);
            x = old + 0.6 * to;
        }
        let mut out = [0.0f32; 8];
        #[allow(clippy::needless_range_loop)]
        for i in 0..8 {
            // Walls take the highs first.
            self.dull[i] = still(self.dull[i] + 0.4 * (self.walls[i].last() - self.dull[i]));
            out[i] = self.dull[i] * self.keep[i];
        }
        let share = out.iter().sum::<f32>() / 4.0;
        for (wall, out) in self.walls.iter_mut().zip(out) {
            wall.put(x * 0.35 + out - share);
        }
        [out[0] - out[2] + out[4] - out[6], out[1] - out[3] + out[5] - out[7]]
    }
}

pub struct Softener {
    /// The song waits here for what iOS makes of it.
    wait: [Vec<f32>; 2],
    at: usize,
    /// The thin voice, left and right.
    thin: [[Filter; 3]; 2],
    room: Room,
    /// How much of the voice is as it was, and how much of it is far away.
    dry: f32,
    far: f32,
    fresh: bool,
}

impl Softener {
    /// `late`: how many samples later iOS hands the sound on.
    pub fn new(late: usize) -> Self {
        let thin = [Filter::above(BODY), Filter::lift(NOSE), Filter::below(AIR)];
        Softener { wait: [vec![0.0; late], vec![0.0; late]], at: 0, thin: [thin; 2], room: Room::new(), dry: 1.0, far: 0.0, fresh: true }
    }

    /// `song` as it went to iOS and `rest` as it came back; the sound to hear
    /// is written over `song`. `level`: how much of the voice stays, 0 to 1.
    /// All of it is the song itself; less of it is further away too.
    pub fn run(&mut self, song: [&mut [f32]; 2], rest: [&[f32]; 2], level: f32) {
        let level = if level.is_finite() { level.clamp(0.0, 1.0) } else { 1.0 };
        let dry = BED + (1.0 - BED) * level.powf(1.3);
        let far = 1.0 - level;
        if self.fresh {
            (self.dry, self.far, self.fresh) = (dry, far, false);
        }
        let late = self.wait[0].len();
        let [left, right] = song;
        for i in 0..left.len() {
            // The slider is followed over some ten milliseconds, without a click.
            self.dry += (dry - self.dry) * 0.002;
            self.far = still(self.far + (far - self.far) * 0.002);
            let mut near = [0.0f32; 2];
            for (side, sound) in [&mut *left, &mut *right].into_iter().enumerate() {
                let mut now = sound[i];
                if late > 0 {
                    std::mem::swap(&mut now, &mut self.wait[side][self.at]);
                }
                let rest = rest[side][i];
                let voice = now - rest;
                near[side] = self.thin[side].iter_mut().fold(voice, |x, f| f.run(x));
                sound[i] = rest + self.dry * voice + self.far * NEAR * near[side];
            }
            // From the middle of the room, whichever side it was sung on.
            let echo = self.room.run((near[0] + near[1]) * 0.5);
            left[i] += self.far * ROOM * echo[0];
            right[i] += self.far * ROOM * echo[1];
            if late > 0 {
                self.at = (self.at + 1) % late;
            }
        }
    }
}

// For Swift. Made away from the audio thread; `run` neither waits nor allocates.

#[unsafe(no_mangle)]
pub extern "C" fn spotifast_sing_new(late: u32) -> *mut Softener {
    Box::into_raw(Box::new(Softener::new(late.min(88_200) as usize)))
}

/// # Safety
/// `it` comes from `spotifast_sing_new` and is in use nowhere else; every
/// sound has `frames` floats, and none is another's.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn spotifast_sing_run(
    it: *mut Softener,
    left: *mut f32,
    right: *mut f32,
    rest_left: *const f32,
    rest_right: *const f32,
    frames: u32,
    level: f32,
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

    const N: usize = 66_150;
    const LATE: usize = 700;

    fn tone(hz: f32, i: usize) -> f32 {
        (2.0 * PI * hz * i as f32 / 44_100.0).sin()
    }
    fn music(i: usize) -> f32 {
        (tone(110.0, i) + tone(165.0, i)) * 0.15
    }
    /// How much of the voice iOS leaves: now some, now none, 40 times a second.
    fn scraps(i: usize) -> f32 {
        if i / 551 % 2 == 0 { 0.1 } else { 0.0 }
    }
    fn heard(hz: f32, level: f32) -> Vec<f32> {
        let mut it = Softener::new(LATE);
        let (mut heard, mut at, mut piece) = (vec![], 0, 371);
        // Pieces of any length, as iOS asks for them.
        while at < N {
            let n = piece.min(N - at);
            let mut l: Vec<f32> = (at..at + n).map(|i| music(i) + 0.3 * tone(hz, i)).collect();
            let mut r: Vec<f32> = l.iter().map(|x| x * 0.5).collect();
            let back: Vec<f32> =
                (at..at + n).map(|i| if i < LATE { 0.0 } else { let i = i - LATE; music(i) + scraps(i) * 0.3 * tone(hz, i) }).collect();
            let half: Vec<f32> = back.iter().map(|x| x * 0.5).collect();
            it.run([&mut l, &mut r], [&back, &half], level);
            heard.extend(l);
            at += n;
            piece = piece * 7 % 1021 + 1;
        }
        heard
    }
    /// How loud the voice is in each piece of a 40th of a second's half, to the whole voice.
    fn voice(hz: f32, level: f32) -> Vec<f32> {
        let heard = heard(hz, level);
        (20..110)
            .map(|p| {
                let (mut s, mut c) = (0.0f32, 0.0f32);
                for i in p * 551..(p + 1) * 551 {
                    let left = heard[i + LATE] - music(i);
                    s += left * tone(hz, i);
                    c += left * (2.0 * PI * hz * i as f32 / 44_100.0).cos();
                }
                (s * s + c * c).sqrt() * 2.0 / 551.0 / 0.3
            })
            .collect()
    }
    fn mean(x: &[f32]) -> f32 {
        x.iter().sum::<f32>() / x.len() as f32
    }

    #[test]
    fn the_whole_voice_is_the_song_itself() {
        let heard = heard(880.0, 1.0);
        for i in 5_000..N {
            let at = i - LATE;
            assert!((heard[i] - music(at) - 0.3 * tone(880.0, at)).abs() < 1e-3);
        }
    }

    #[test]
    fn what_is_left_is_steady() {
        for hz in [240.0, 480.0, 960.0, 1_500.0, 2_880.0, 6_000.0] {
            let left = voice(hz, 0.0);
            let (least, most) = left.iter().skip(20).fold((f32::MAX, 0.0f32), |a, x| (a.0.min(*x), a.1.max(*x)));
            println!("{hz} Hz: {least:.3} to {most:.3}");
            // iOS alone goes from nothing to a tenth and back.
            assert!(least > 0.03 && most < least * 3.2, "{hz} Hz: {least} to {most}");
            assert!(most < 0.5, "{hz} Hz: {most}");
        }
    }

    /// The singer alone, all of it found by iOS, with the slider down: a word
    /// of noise, and what is heard of it, left and right.
    fn word(hz: Option<f32>, level: f32) -> [Vec<f32>; 2] {
        let mut it = Softener::new(0);
        let mut seed = 1u32;
        let mut l: Vec<f32> = (0..N)
            .map(|i| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                let x = hz.map_or((seed >> 8) as f32 / (1 << 23) as f32 - 1.0, |hz| tone(hz, i));
                if i < 22_050 { x * 0.3 } else { 0.0 }
            })
            .collect();
        let mut r = l.clone();
        let none = vec![0.0; N];
        it.run([&mut l, &mut r], [&none, &none], level);
        [l, r]
    }
    fn power(x: &[f32]) -> f32 {
        (x.iter().map(|x| x * x).sum::<f32>() / x.len() as f32).sqrt()
    }

    /// Not a dull voice behind a door: its body goes first, its nose stays longest.
    #[test]
    fn the_voice_is_thin_and_nasal() {
        // Several tones each: a room favours some and swallows others.
        let left = |hz: f32| (0..7).map(|n| power(&word(Some(hz * (0.85 + 0.05 * n as f32)), 0.0)[0][8_000..22_000]) / 0.212).sum::<f32>() / 7.0;
        let (body, nose, air) = (left(180.0), left(1_500.0), left(8_000.0));
        println!("body {body:.3} nose {nose:.3} air {air:.3}");
        assert!(nose > 2.0 * body && nose > 2.0 * air, "body {body} nose {nose} air {air}");
        assert!(nose < 0.45, "{nose}: the singer is still there");
    }

    /// It hangs in the air for a moment after the word, wider than the singer was, and is gone soon.
    #[test]
    fn the_voice_stands_far_away() {
        let [l, r] = word(None, 0.0);
        let during = power(&l[8_000..22_000]);
        let after = power(&l[22_500..25_000]);
        let later = power(&l[50_000..60_000]);
        let apart: Vec<f32> = l.iter().zip(&r).map(|(a, b)| a - b).collect();
        let wide = power(&apart[8_000..22_000]);
        println!("all {:.3} during {during:.4} after {after:.4} later {later:.6} wide {wide:.4}", 0.173);
        assert!(after > 0.25 * during, "no room: {during} then {after}");
        assert!(later < 0.01 * during, "it rings on: {later}");
        assert!(wide > 0.3 * during, "all in one spot: {wide}");
        // With the whole voice there is no room at all.
        assert!(power(&word(None, 1.0)[0][22_500..25_000]) < 1e-6);
    }

    /// Where nobody sings nothing is added.
    #[test]
    fn the_music_is_left_alone() {
        let mut it = Softener::new(0);
        let song: Vec<f32> = (0..N).map(music).collect();
        let (mut l, mut r) = (song.clone(), song.clone());
        it.run([&mut l, &mut r], [&song, &song], 0.0);
        assert!(l.iter().zip(&song).all(|(a, b)| (a - b).abs() < 1e-6));
    }

    #[test]
    fn the_slider_goes_one_way() {
        for hz in [180.0, 240.0, 700.0, 1_500.0, 2_880.0, 7_000.0] {
            let loud: Vec<f32> = [0.0, 0.25, 0.5, 0.75, 1.0].iter().map(|l| mean(&voice(hz, *l))).collect();
            assert!(loud.windows(2).all(|w| w[0] + 0.05 < w[1]), "{hz} Hz: {loud:?}");
        }
        assert!(heard(880.0, f32::NAN).iter().all(|x| x.is_finite()));
    }
}
