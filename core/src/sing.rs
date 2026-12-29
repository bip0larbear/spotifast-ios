//! Sing's second step. iOS takes its guess of the voice out of the song. Where
//! the guess is off, scraps of the singer come and go: it buzzes and pumps like
//! the noise cancelling of a phone call. A quiet, dull and steady voice is laid
//! under it here, so what is left of the singer is always there, like someone
//! behind a door, and the music is as full as iOS left it.

/// What stays of the voice with the slider all the way down, low and high.
const LOW: f32 = 0.28;
const HIGH: f32 = 0.075;
/// Where the door begins to close, in Hz.
const DOOR: f32 = 450.0;

pub struct Softener {
    /// The song waits here for what iOS makes of it.
    wait: [Vec<f32>; 2],
    at: usize,
    /// The low part of the voice, left and right.
    dull: [f32; 2],
    share: f32,
    low: f32,
    high: f32,
    fresh: bool,
}

impl Softener {
    /// `late`: how many samples later iOS hands the sound on.
    pub fn new(late: usize) -> Self {
        let share = 1.0 - (-2.0 * std::f32::consts::PI * DOOR / 44_100.0).exp();
        Softener { wait: [vec![0.0; late], vec![0.0; late]], at: 0, dull: [0.0; 2], share, low: 1.0, high: 1.0, fresh: true }
    }

    /// `song` as it went to iOS and `rest` as it came back; the sound to hear
    /// is written over `song`. `level`: how much of the voice stays, 0 to 1.
    /// All of it is the song itself; less of it is duller too.
    pub fn run(&mut self, song: [&mut [f32]; 2], rest: [&[f32]; 2], level: f32) {
        let level = if level.is_finite() { level.clamp(0.0, 1.0) } else { 1.0 };
        let low = LOW + (1.0 - LOW) * level;
        let high = HIGH + (1.0 - HIGH) * level.powf(1.6);
        if self.fresh {
            (self.low, self.high, self.fresh) = (low, high, false);
        }
        let late = self.wait[0].len();
        let [left, right] = song;
        for i in 0..left.len() {
            // The slider is followed over some ten milliseconds, without a click.
            self.low += (low - self.low) * 0.002;
            self.high += (high - self.high) * 0.002;
            for (side, sound) in [&mut *left, &mut *right].into_iter().enumerate() {
                let mut now = sound[i];
                if late > 0 {
                    std::mem::swap(&mut now, &mut self.wait[side][self.at]);
                }
                let rest = rest[side][i];
                let voice = now - rest;
                let dull = &mut self.dull[side];
                *dull += self.share * (voice - *dull);
                if dull.abs() < 1e-15 {
                    *dull = 0.0;
                }
                sound[i] = rest + self.high * voice + (self.low - self.high) * *dull;
            }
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
    use std::f32::consts::PI;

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
            assert!(l.iter().zip(&r).all(|(a, b)| (a * 0.5 - b).abs() < 1e-5));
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
    fn what_is_left_is_steady_and_dull() {
        for hz in [240.0, 480.0, 960.0, 2_880.0] {
            let left = voice(hz, 0.0);
            let (least, most) = left.iter().fold((f32::MAX, 0.0f32), |a, x| (a.0.min(*x), a.1.max(*x)));
            // iOS alone goes from nothing to a tenth and back.
            assert!(least > 0.05 && most < least * 2.6, "{hz} Hz: {least} to {most}");
        }
        assert!(mean(&voice(240.0, 0.0)) > 2.0 * mean(&voice(2_880.0, 0.0)));
        assert!(mean(&voice(240.0, 0.0)) < 0.4);
    }

    #[test]
    fn the_slider_goes_one_way() {
        for hz in [240.0, 2_880.0] {
            let loud: Vec<f32> = [0.0, 0.25, 0.5, 0.75, 1.0].iter().map(|l| mean(&voice(hz, *l))).collect();
            assert!(loud.windows(2).all(|w| w[0] + 0.05 < w[1]), "{hz} Hz: {loud:?}");
        }
        assert!(heard(880.0, f32::NAN).iter().all(|x| x.is_finite()));
    }
}
