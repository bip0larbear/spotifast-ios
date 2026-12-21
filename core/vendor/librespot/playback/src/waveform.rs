//! Spotifast: the real loudness shape of a song, for the waveform seek bar.
//!
//! Once a song's whole file is in the cache (the player downloads all of it in
//! the background), it is decoded again off the playback path, as fast as the
//! phone can, and cut into `BARS` peaks of 0–255. The result is kept in a
//! small file per song, so a song heard once shows its waveform at once from
//! then on. No extra data is downloaded: only the cached file is read.

use std::{
    collections::HashSet,
    fs,
    io::{Read, Seek},
    path::PathBuf,
    sync::{Mutex, OnceLock},
    thread,
    time::{Duration, Instant},
};

use log::{debug, warn};
use symphonia::core::probe::Hint;

use crate::{
    audio::AudioDecrypt,
    core::{FileId, Session, SpotifyId, audio_key::AudioKey},
    decoder::{AudioDecoder, AudioPacket, SymphoniaDecoder},
    metadata::audio::{AudioFileFormat, AudioFiles},
    player::Subfile,
};

/// How many bars a waveform has.
pub const BARS: usize = 100;
/// Spotify's Ogg files start with its own header, which the decoder skips.
const OGG_HEADER_END: u64 = 0xa7;
/// Give up waiting for the download after this long (a skipped song).
const WAIT_LIMIT: Duration = Duration::from_secs(240);

type Notify = Box<dyn Fn(String) + Send + Sync>;

struct Sink {
    dir: PathBuf,
    notify: Notify,
}

static SINK: OnceLock<Sink> = OnceLock::new();
static BUSY: OnceLock<Mutex<HashSet<SpotifyId>>> = OnceLock::new();

/// Where waveforms are kept, and who to tell (with the song's URI) when one is ready.
pub fn set_sink(dir: PathBuf, notify: impl Fn(String) + Send + Sync + 'static) {
    let _ = fs::create_dir_all(&dir);
    let _ = SINK.set(Sink {
        dir,
        notify: Box::new(notify),
    });
}

fn path_for(dir: &std::path::Path, track: &SpotifyId) -> Option<PathBuf> {
    Some(dir.join(format!("{}.wave", track.to_base62())))
}

/// A waveform measured earlier, if there is one.
pub fn stored(track: &SpotifyId) -> Option<Vec<u8>> {
    let sink = SINK.get()?;
    let bars = fs::read(path_for(&sink.dir, track)?).ok()?;
    (bars.len() == BARS).then_some(bars)
}

/// Starts measuring a song's waveform in the background, unless it is already
/// known or being measured.
pub(crate) fn measure_when_cached(
    session: &Session,
    track: SpotifyId,
    file: FileId,
    format: AudioFileFormat,
    key: Option<AudioKey>,
) {
    let Some(sink) = SINK.get() else { return };
    let Some(path) = path_for(&sink.dir, &track) else {
        return;
    };
    if path.exists() {
        return;
    }
    let Some(cache) = session.cache().cloned() else {
        return;
    };
    {
        let mut busy = BUSY
            .get_or_init(|| Mutex::new(HashSet::new()))
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        if !busy.insert(track) {
            return;
        }
    }
    let uri = format!("spotify:track:{}", track.to_base62());
    let _ = thread::Builder::new()
        .name("waveform".into())
        .spawn(move || {
            let started = Instant::now();
            let measured = loop {
                if let Some(cached) = cache.file(file) {
                    break measure(cached, format, key);
                }
                if started.elapsed() > WAIT_LIMIT {
                    break None;
                }
                thread::sleep(Duration::from_millis(400));
            };
            if let Some(bars) = measured {
                if fs::write(&path, &bars).is_ok() {
                    debug!("Waveform ready for {uri} after {:?}", started.elapsed());
                    (sink.notify)(uri);
                }
            }
            if let Some(busy) = BUSY.get() {
                busy.lock().unwrap_or_else(|e| e.into_inner()).remove(&track);
            }
        });
}

/// Decodes a whole file and returns `BARS` peaks, loudest = 255.
fn measure<F>(file: F, format: AudioFileFormat, key: Option<AudioKey>) -> Option<Vec<u8>>
where
    F: Read + Seek + Send + Sync + 'static,
{
    let mut decrypted = AudioDecrypt::new(key, file);
    let length = decrypted.seek(std::io::SeekFrom::End(0)).ok()?;
    let offset = if AudioFiles::is_ogg_vorbis(format) {
        OGG_HEADER_END
    } else {
        0
    };
    let source = Subfile::new(decrypted, offset, length).ok()?;
    let mut hint = Hint::new();
    if let Some(mime) = AudioFiles::mime_type(format) {
        hint.mime_type(mime);
    }
    let mut decoder = SymphoniaDecoder::new(source, hint)
        .map_err(|e| warn!("Waveform: can't open the file: {e}"))
        .ok()?;

    // Loudness (sum of squares) per decoded packet, about 20 ms of sound each,
    // cut into bars at the end. Loudness, not peaks: mastered songs peak near
    // the top almost everywhere, so peaks would draw a flat block.
    let mut peaks: Vec<(f64, usize)> = Vec::with_capacity(16_000);
    loop {
        match decoder.next_packet() {
            Ok(Some((_, AudioPacket::Samples(samples)))) => {
                let energy = samples.iter().map(|s| s * s).sum::<f64>();
                peaks.push((energy, samples.len()));
            }
            Ok(Some(_)) => {}
            Ok(None) => break,
            Err(e) => {
                warn!("Waveform: decoding stopped: {e}");
                break;
            }
        }
    }
    let total: usize = peaks.iter().map(|p| p.1).sum();
    if total == 0 {
        return None;
    }
    let mut energy = vec![0.0f64; BARS];
    let mut samples = vec![0usize; BARS];
    let mut at = 0usize;
    for (e, count) in peaks {
        let bar = (at * BARS / total).min(BARS - 1);
        energy[bar] += e;
        samples[bar] += count;
        at += count;
    }
    let rms: Vec<f64> = energy
        .iter()
        .zip(&samples)
        .map(|(e, n)| if *n == 0 { 0.0 } else { (e / *n as f64).sqrt() })
        .collect();
    let loudest = rms.iter().cloned().fold(0.0f64, f64::max).max(1e-6);
    // A gentle curve so quiet parts still show; never fully flat.
    Some(
        rms.iter()
            .map(|r| (((r / loudest).powf(1.4) * 0.92 + 0.08).min(1.0) * 255.0) as u8)
            .collect(),
    )
}
