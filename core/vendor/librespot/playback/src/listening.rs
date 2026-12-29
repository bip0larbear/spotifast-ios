use std::time::{Duration, SystemTime};

use librespot_core::{
    Error, FileId, Session, SpotifyUri,
    listening::{self, EndReason, ListeningReporter, PlaybackReport},
};
use librespot_metadata::audio::AudioFileFormat;
use tokio::sync::mpsc;

pub(crate) enum ReportCommand {
    Report(u64, Session, Box<PlaybackReport>),
}

async fn run_reports(mut receiver: mpsc::Receiver<ReportCommand>, session: Session) {
    let mut reporter = ListeningReporter::new(session);
    let mut of = 0;
    while let Some(ReportCommand::Report(generation, session, play)) = receiver.recv().await {
        // Its last seconds are decoded before they are heard.
        if let Ok(left) = play.ended_at.duration_since(SystemTime::now()) {
            tokio::time::sleep(left.min(Duration::from_secs(15))).await;
        }
        // Turned off since: it stays here.
        if !listening::reporting() {
            listening::note_kept(play.played, "switched off meanwhile");
            continue;
        }
        if generation != of {
            of = generation;
            reporter = ListeningReporter::new(session);
        }
        let from = std::time::Instant::now();
        let result = tokio::time::timeout(Duration::from_secs(60), reporter.report(&play))
            .await
            .unwrap_or_else(|_| Err(Error::deadline_exceeded("timed out")));
        if let Err(error) = &result {
            warn!("Unable to report a play: {error}");
        }
        listening::note(&result, play.played, from.elapsed());
    }
}

pub(crate) fn reporter(session: Session) -> mpsc::Sender<ReportCommand> {
    let (sender, receiver) = mpsc::channel(32);
    session.spawn(run_reports(receiver, session.clone()));
    sender
}

#[derive(Clone, Copy)]
pub(crate) struct LoadedAudioFile {
    pub id: FileId,
    pub format: AudioFileFormat,
}

pub(crate) struct PlaybackStatistics {
    uri: SpotifyUri,
    file: LoadedAudioFile,
    context_uri: Option<String>,
    started_at: Option<SystemTime>,
    /// Of the song itself, and at the speed it was heard at.
    samples: u64,
    heard: f64,
}

impl PlaybackStatistics {
    pub fn new(uri: SpotifyUri, file: LoadedAudioFile, context_uri: Option<String>) -> Self {
        Self {
            uri,
            file,
            context_uri,
            started_at: None,
            samples: 0,
            heard: 0.0,
        }
    }

    /// Loading `uri` at `position_ms` carries on with this play.
    pub fn goes_on(&self, uri: &SpotifyUri, position_ms: u32) -> bool {
        position_ms > 0 && self.uri == *uri && self.samples > 0
    }

    pub fn written(&mut self, samples: usize, at: SystemTime) {
        if samples > 0 {
            self.started_at.get_or_insert_with(|| at + listening::ahead());
            self.samples = self.samples.saturating_add(samples as u64);
            // Faster takes less of your time; slower never counts for more
            // than the song itself.
            self.heard += samples as f64 / listening::speed().max(1.0);
        }
    }

    pub fn finish(self, reason: EndReason, at: SystemTime) -> Option<PlaybackReport> {
        self.finish_without(listening::take_unheard(), listening::ahead(), reason, at)
    }

    /// `unheard`: decoded, then thrown away by a skip or a seek. `ahead`:
    /// decoded and still to be heard.
    fn finish_without(
        self,
        unheard: u64,
        ahead: Duration,
        reason: EndReason,
        at: SystemTime,
    ) -> Option<PlaybackReport> {
        let started_at = self.started_at?;
        let samples = self.samples.saturating_sub(unheard);
        let heard = self.heard * samples as f64 / self.samples.max(1) as f64;
        let time = |samples: f64| {
            Duration::from_millis((samples * 1000.0 / crate::SAMPLES_PER_SECOND as f64) as u64)
        };
        // A song only passed by on the way to another wasn't played.
        if time(heard) < Duration::from_secs(1) {
            return None;
        }
        let format = match self.file.format {
            AudioFileFormat::OGG_VORBIS_96 => "Vorbis 96 kbps",
            AudioFileFormat::OGG_VORBIS_160 => "Vorbis 160 kbps",
            AudioFileFormat::OGG_VORBIS_320 => "Vorbis 320 kbps",
            AudioFileFormat::MP3_96 => "MP3 96 kbps",
            AudioFileFormat::MP3_160 => "MP3 160 kbps",
            AudioFileFormat::MP3_256 => "MP3 256 kbps",
            AudioFileFormat::MP3_320 => "MP3 320 kbps",
            _ => return None,
        };
        Some(PlaybackReport {
            uri: self.uri,
            file_id: self.file.id,
            context_uri: self.context_uri,
            audio_format: format.into(),
            started_at,
            ended_at: at + ahead,
            played: time(heard),
            of_the_song: time(samples as f64),
            reason,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::SAMPLES_PER_SECOND;

    const SONG: &str = "spotify:track:72AZ3V52rs9NfgMNhALxln";

    fn play(seconds: usize) -> PlaybackStatistics {
        let file = LoadedAudioFile {
            id: FileId([1; 20]),
            format: AudioFileFormat::OGG_VORBIS_320,
        };
        let mut play = PlaybackStatistics::new(SpotifyUri::from_uri(SONG).unwrap(), file, None);
        play.samples = (seconds * SAMPLES_PER_SECOND as usize) as u64;
        play.heard = play.samples as f64;
        play.started_at = Some(SystemTime::UNIX_EPOCH);
        play
    }

    fn told(play: PlaybackStatistics, unheard_seconds: u64) -> Option<PlaybackReport> {
        let unheard = unheard_seconds * SAMPLES_PER_SECOND as u64;
        play.finish_without(unheard, Duration::ZERO, EndReason::EndPlay, SystemTime::now())
    }

    #[test]
    fn only_what_was_heard_counts() {
        assert_eq!(told(play(40), 0).unwrap().played, Duration::from_secs(40));
        let skipped = told(play(40), 10).unwrap();
        assert_eq!(skipped.played, Duration::from_secs(30), "sound waiting when it was skipped");
        assert!(told(play(8), 10).is_none(), "skipped before any of it was heard");
        assert!(told(play(0), 0).is_none(), "loaded, never played");
    }

    #[test]
    fn a_faster_song_takes_less_time() {
        let mut fast = play(60);
        fast.heard /= 1.5;
        let report = told(fast, 0).unwrap();
        assert_eq!(report.played, Duration::from_secs(40));
        assert_eq!(report.of_the_song, Duration::from_secs(60));
    }

    #[test]
    fn the_same_song_loaded_again_further_on_is_one_play() {
        let song = SpotifyUri::from_uri(SONG).unwrap();
        let other = SpotifyUri::from_uri("spotify:track:4uLU6hMCjMI75M1A2tKUQC").unwrap();
        assert!(play(20).goes_on(&song, 20_000));
        assert!(!play(20).goes_on(&song, 0), "repeated, so played again");
        assert!(!play(20).goes_on(&other, 20_000));
    }

    #[test]
    fn the_end_is_when_it_was_heard() {
        let now = SystemTime::now();
        let ahead = Duration::from_secs(9);
        let report = play(200).finish_without(0, ahead, EndReason::TrackDone, now).unwrap();
        assert_eq!(report.ended_at, now + ahead);
    }
}
