//! Reports audio that a player actually delivered to its output.
//!
//! Spotifast: from librespot's pull request 1759, which its author withdrew.
//! Off unless `set_reporting(true)`: these are Spotify's own private messages.
use std::{
    io::Write,
    sync::{
        Mutex, OnceLock,
        atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering},
    },
    time::{Duration, Instant, SystemTime},
};

use crate::{Error, FileId, Session, SpotifyUri, config, protocol};
use data_encoding::HEXLOWER;
use flate2::{Compression, write::GzEncoder};
use protobuf::Message;
use protocol::{
    RawCoreStream::RawCoreStream,
    gabito::{
        EventEnvelope, PublishEventsRequest, PublishEventsResponse, event_envelope::EventFragment,
    },
};
use rand::RngCore;
use sha1::{Digest, Sha1};
use uuid::Uuid;

// Event schema compatibility identifiers observed in desktop 1.2.96.518.
// The receiver accepts other values without error, but history ingestion may
// discard the event later. Keep these separate from librespot's own version.
const REPORTING_VERSION: &str = "1.2.96.518";
const REPORTING_VERSION_CODE: i64 = 129600518;
const REPORTING_CORE_VERSION: i64 = 6005400000002005;
const REPORTING_SDK: &str = "0.9.4-rl-essopt-loginsend-onlinesend-bcdsend-heartbeat300.0s/30.0s-modern-payload125kB-batch100";

static REPORTING: AtomicBool = AtomicBool::new(false);
static SPEED: AtomicU32 = AtomicU32::new(1000);
/// Samples decoded, then thrown away by a skip or a seek.
static UNHEARD: AtomicU64 = AtomicU64::new(0);
/// How much sound is decoded and not yet heard.
static AHEAD: OnceLock<fn() -> Duration> = OnceLock::new();
static TOLD: Mutex<(u64, String)> = Mutex::new((0, String::new()));
/// For the app's log: how each went, never which song.
/// Those of over half a minute: Spotify lists no shorter ones.
static LONG: AtomicU64 = AtomicU64::new(0);
static NOTES: Mutex<Vec<String>> = Mutex::new(Vec::new());

pub fn set_reporting(on: bool) {
    REPORTING.store(on, Ordering::Relaxed);
}

pub fn reporting() -> bool {
    REPORTING.load(Ordering::Relaxed)
}

pub fn set_speed(speed: f32) {
    SPEED.store((speed.clamp(0.25, 4.0) * 1000.0) as u32, Ordering::Relaxed);
}

pub fn speed() -> f64 {
    SPEED.load(Ordering::Relaxed) as f64 / 1000.0
}

pub fn add_unheard(samples: u64) {
    UNHEARD.fetch_add(samples, Ordering::Relaxed);
}

pub fn take_unheard() -> u64 {
    UNHEARD.swap(0, Ordering::Relaxed)
}

pub fn set_ahead(probe: fn() -> Duration) {
    let _ = AHEAD.set(probe);
}

pub fn ahead() -> Duration {
    AHEAD.get().map_or(Duration::ZERO, |probe| probe())
}

/// Accepted plays long enough for Spotify's own list.
pub fn long_ones() -> u64 {
    LONG.load(Ordering::Relaxed)
}

/// What the app's log hasn't got yet.
pub fn take_notes() -> Vec<String> {
    NOTES.lock().map(|mut notes| std::mem::take(&mut *notes)).unwrap_or_default()
}

fn write(note: String) {
    if let Ok(mut notes) = NOTES.lock() {
        if notes.len() < 50 {
            notes.push(note);
        }
    }
}

/// One was heard, but isn't sent.
pub fn note_kept(played: Duration, why: &str) {
    write(format!("a play of {} s wasn't sent: {why}", played.as_secs()));
}

/// How the last one went, for `told` and the log.
pub fn note(result: &Result<(), Error>, played: Duration, took: Duration) {
    let (heard, took) = (played.as_secs(), took.as_millis());
    if result.is_ok() && heard > 30 {
        LONG.fetch_add(1, Ordering::Relaxed);
    }
    write(match result {
        Ok(()) => format!("a play of {heard} s sent, Spotify accepted it ({took} ms)"),
        Err(error) => format!("a play of {heard} s sent, but it failed after {took} ms: {error}"),
    });
    if let Ok(mut told) = TOLD.lock() {
        match result {
            Ok(()) => *told = (told.0 + 1, String::new()),
            Err(error) => told.1 = error.to_string(),
        }
    }
}

/// Plays Spotify took since the app opened, and why the last one failed.
pub fn told() -> (u64, String) {
    TOLD.lock().map(|told| told.clone()).unwrap_or_default()
}

#[derive(Clone, Copy, Debug)]
pub enum EndReason {
    TrackDone,
    EndPlay,
}

/// A completed playback, measured from rendered audio rather than elapsed time
/// or the position of the seek cursor. Local files must not be reported.
#[derive(Debug)]
pub struct PlaybackReport {
    pub uri: SpotifyUri,
    pub file_id: FileId,
    pub audio_format: String,
    pub context_uri: Option<String>,
    pub started_at: SystemTime,
    pub ended_at: SystemTime,
    pub played: Duration,
    /// How much of the song that was: more than `played` when sped up.
    pub of_the_song: Duration,
    pub reason: EndReason,
}

fn timestamp(time: SystemTime) -> i64 {
    time.duration_since(SystemTime::UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
        .min(i64::MAX as u128) as i64
}

fn stream_message(report: &PlaybackReport, audio_id: &[u8]) -> RawCoreStream {
    let played = report.played.as_millis().min(i32::MAX as u128) as i32;
    RawCoreStream {
        playback_id: Some(Uuid::new_v4().as_bytes().to_vec()),
        parent_playback_id: Some(vec![0; 16]),
        stream_id: Some(Uuid::new_v4().as_bytes().to_vec()),
        media_id: Some(report.file_id.0.to_vec()),
        audio_id: Some(HEXLOWER.encode(audio_id).into_bytes()),
        media_type: Some("audio".into()),
        video_session_id: Some(String::new()),
        content_uri: Some(report.uri.to_string()),
        play_context: Some(
            report
                .context_uri
                .clone()
                .unwrap_or_else(|| report.uri.to_string()),
        ),
        displayed_content_uri: Some(String::new()),
        audio_format: Some(report.audio_format.clone()),
        playback_start_time: Some(timestamp(report.started_at)),
        end_timestamp: Some(timestamp(report.ended_at)),
        ms_played: Some(played),
        ms_played_nominal: Some(report.of_the_song.as_millis().min(i32::MAX as u128) as i32),
        ms_played_overlapping: Some(0),
        ms_played_video: Some(0),
        ms_played_fullscreen: Some(0),
        ms_played_external: Some(0),
        ms_played_nominal_overlapping: Some(0),
        ms_narration_overlapping: Some(0),
        ms_trimmed: Some(0),
        ms_nominal_trimmed: Some(0),
        reason_start: Some("playbtn".into()),
        reason_end: Some(
            match report.reason {
                EndReason::TrackDone => "trackdone",
                EndReason::EndPlay => "endplay",
            }
            .into(),
        ),
        source_start: Some("librespot".into()),
        source_end: Some("librespot".into()),
        referrer: Some("unknown".into()),
        provider: Some("context".into()),
        streaming_rule: Some("none".into()),
        live: Some(false),
        content_is_downloaded: Some(false),
        incognito_mode: Some(false),
        client_offline_at_stream_start: Some(false),
        social_listening: Some(false),
        is_assumed_premium: Some(true),
        connect_controller_device_id_v2: Some("local".into()),
        core_version: Some(REPORTING_CORE_VERSION),
        core_bundle: Some("full".into()),
        playback_stack: Some("boombox".into()),
        playback_stacks: vec!["boombox".into()],
        orchestration_stack: Some("context-player".into()),
        controlling_device_brand: Some("librespot".into()),
        controlling_device_model: Some("librespot".into()),
        controlling_device_type: Some("computer".into()),
        ..Default::default()
    }
}

fn check_response(bytes: &[u8]) -> Result<(), Error> {
    let response = PublishEventsResponse::parse_from_bytes(bytes)?;
    if let Some(error) = response.error.first() {
        let message = format!(
            "Listening event rejected: index {}, reason {}",
            error.index, error.reason
        );
        return Err(if error.transient {
            Error::unavailable(message)
        } else {
            Error::failed_precondition(message)
        });
    }
    Ok(())
}

async fn publish_with_retry<F, Fut>(
    body: &[u8],
    delay: Duration,
    mut publish: F,
) -> Result<(), Error>
where
    F: FnMut(Vec<u8>) -> Fut,
    Fut: std::future::Future<Output = Result<Vec<u8>, Error>>,
{
    for attempt in 0..3 {
        let response = publish(body.to_vec()).await?;
        match check_response(&response) {
            Err(error) if error.kind == crate::error::ErrorKind::Unavailable && attempt < 2 => {
                tokio::time::sleep(delay * (1 << attempt)).await;
            }
            result => return result,
        }
    }
    unreachable!()
}

fn validate_audio_id(audio_id: &[u8]) -> Result<(), Error> {
    if audio_id.is_empty() {
        return Err(Error::failed_precondition(
            "Listening metadata has no audio identity",
        ));
    }
    Ok(())
}

/// Serializes completed listens using Spotify's event transport. Construct one
/// reporter per player and call it from an asynchronous task, never an audio sink.
pub struct ListeningReporter {
    session: Session,
    app_session_id: Vec<u8>,
    sequence_id: Vec<u8>,
    sequence: i64,
    clock: Instant,
}

impl ListeningReporter {
    pub fn new(session: Session) -> Self {
        let mut sequence_id = vec![0; 20];
        rand::rng().fill_bytes(&mut sequence_id);
        Self {
            session,
            app_session_id: Uuid::new_v4().as_bytes().to_vec(),
            sequence_id,
            sequence: 0,
            clock: Instant::now(),
        }
    }

    /// Reports only nonempty Spotify playback. The payload and sequence identity
    /// are retained across transport retries so a retry cannot become a new play.
    pub async fn report(&mut self, report: &PlaybackReport) -> Result<(), Error> {
        if report.played.is_zero() {
            return Ok(());
        }
        if !matches!(
            report.uri,
            SpotifyUri::Track { .. } | SpotifyUri::Episode { .. }
        ) {
            return Err(Error::invalid_argument(
                "Only Spotify audio can be reported",
            ));
        }
        let data = self
            .session
            .spclient()
            .get_metadata(
                protocol::extension_kind::ExtensionKind::AUDIO_FILES,
                &report.uri,
            )
            .await?;
        let files =
            protocol::audio_files_extension::AudioFilesExtensionResponse::parse_from_bytes(&data)?;
        validate_audio_id(&files.audio_id)?;
        let mut message = stream_message(report, &files.audio_id);
        message.player_session_id = Some(HEXLOWER.encode(&self.app_session_id));
        self.sequence += 1;
        let mut envelope = EventEnvelope {
            event_name: "RawCoreStream".into(),
            sequence_id: self.sequence_id.clone(),
            sequence_number: self.sequence,
            ..Default::default()
        };
        fn fragment<M: Message>(name: &str, message: M) -> Result<EventFragment, Error> {
            Ok(EventFragment {
                name: name.into(),
                data: message.write_to_bytes()?,
                ..Default::default()
            })
        }
        envelope.event_fragment = vec![
            fragment("message", message)?,
            fragment(
                "context_client_id",
                protocol::context_client_id::ClientId {
                    value: HEXLOWER
                        .decode(self.session.client_id().as_bytes())
                        .map_err(Error::invalid_argument)?,
                    ..Default::default()
                },
            )?,
            fragment(
                "context_installation_id",
                protocol::context_installation_id::InstallationId {
                    value: Sha1::digest(self.session.device_id().as_bytes())[..16].to_vec(),
                    ..Default::default()
                },
            )?,
            fragment(
                "context_application_desktop",
                protocol::context_application_desktop::ApplicationDesktop {
                    version_string: REPORTING_VERSION.into(),
                    version_code: REPORTING_VERSION_CODE,
                    session_id: self.app_session_id.clone(),
                    ..Default::default()
                },
            )?,
            fragment(
                "context_device_desktop",
                protocol::context_device_desktop::DeviceDesktop {
                    platform_type: config::OS.into(),
                    device_manufacturer: "librespot".into(),
                    device_model: "librespot".into(),
                    device_id: self.session.device_id().into(),
                    os_version: config::os_version(),
                    ..Default::default()
                },
            )?,
            fragment(
                "context_time",
                protocol::context_time::Time {
                    value: timestamp(report.ended_at),
                    ..Default::default()
                },
            )?,
            fragment(
                "context_monotonic_clock",
                protocol::context_monotonic_clock::MonotonicClock {
                    id: 1,
                    value: self.clock.elapsed().as_millis().min(i64::MAX as u128) as i64,
                    ..Default::default()
                },
            )?,
            fragment(
                "context_sdk",
                protocol::context_sdk::Sdk {
                    version_name: REPORTING_SDK.into(),
                    type_: "cpp".into(),
                    ..Default::default()
                },
            )?,
            EventFragment {
                name: "context_client_context_id".into(),
                ..Default::default()
            },
        ];
        let request = PublishEventsRequest {
            event: vec![envelope],
            ..Default::default()
        };
        let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(&request.write_to_bytes()?)?;
        let body = encoder.finish()?;
        let session = &self.session;
        publish_with_retry(&body, Duration::from_secs(1), |body| async move {
            Ok(session
                .spclient()
                .publish_listening_events(&body)
                .await?
                .to_vec())
        })
        .await
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use protobuf::Message;

    #[test]
    fn every_play_is_written_down_once() {
        take_notes();
        note(&Ok(()), Duration::from_millis(187_400), Duration::from_millis(320));
        note(&Err(Error::unavailable("no answer")), Duration::from_secs(12), Duration::from_secs(1));
        note_kept(Duration::from_secs(9), "switched off");
        let notes = take_notes();
        assert_eq!(notes.len(), 3);
        assert_eq!(notes[0], "a play of 187 s sent, Spotify accepted it (320 ms)");
        assert!(notes[1].starts_with("a play of 12 s sent, but it failed after 1000 ms") && notes[1].contains("no answer"));
        assert_eq!(notes[2], "a play of 9 s wasn't sent: switched off");
        assert!(take_notes().is_empty());
        // One was accepted and long enough; short or failed ones don't count.
        assert_eq!(long_ones(), 1);
    }

    #[tokio::test]
    async fn transient_event_rejection_retries_the_same_payload() {
        let mut bodies = Vec::new();
        publish_with_retry(b"serialized event", Duration::ZERO, |body| {
            bodies.push(body.to_vec());
            std::future::ready(Ok(if bodies.len() == 1 {
                vec![0x0a, 0x04, 0x10, 0x01, 0x18, 0x02]
            } else {
                vec![]
            }))
        })
        .await
        .unwrap();
        assert_eq!(bodies, vec![b"serialized event".to_vec(); 2]);
    }

    #[tokio::test]
    async fn permanent_event_rejection_is_not_retried() {
        let mut attempts = 0;
        let result = publish_with_retry(b"event", Duration::ZERO, |_| {
            attempts += 1;
            std::future::ready(Ok(vec![0x0a, 0x02, 0x18, 0x02]))
        })
        .await;
        assert!(result.is_err());
        assert_eq!(attempts, 1);
    }

    #[test]
    fn missing_audio_identity_is_rejected() {
        assert!(validate_audio_id(&[]).is_err());
        assert!(validate_audio_id(&[1; 16]).is_ok());
    }

    #[test]
    fn successful_http_response_with_event_error_is_rejected() {
        assert!(check_response(&[]).is_ok());
        // PublishEventsResponse.error[0]: index = 0, reason = 2.
        assert!(check_response(&[0x0a, 0x02, 0x18, 0x02]).is_err());
    }

    #[test]
    fn end_report_preserves_rendered_time_and_audio_identity_on_the_wire() {
        let report = PlaybackReport {
            uri: SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap(),
            file_id: FileId([0x17; 20]),
            audio_format: "Vorbis 320 kbps".into(),
            context_uri: Some("spotify:album:example".into()),
            started_at: SystemTime::UNIX_EPOCH + Duration::from_millis(1_700_000_000_000),
            ended_at: SystemTime::UNIX_EPOCH + Duration::from_millis(1_700_000_180_000),
            played: Duration::from_millis(32_125),
            of_the_song: Duration::from_millis(32_125),
            reason: EndReason::EndPlay,
        };
        let encoded = stream_message(&report, &[0xab; 16])
            .write_to_bytes()
            .unwrap();
        let decoded = RawCoreStream::parse_from_bytes(&encoded).unwrap();
        assert_eq!(decoded.ms_played(), 32_125);
        assert_eq!(decoded.ms_played_nominal(), 32_125);
        assert_eq!(decoded.media_id(), &[0x17; 20]);
        assert_eq!(decoded.audio_id(), b"abababababababababababababababab");
        assert_eq!(decoded.content_uri(), report.uri.to_string());
        assert_eq!(decoded.play_context(), "spotify:album:example");
        assert_eq!(decoded.playback_start_time(), 1_700_000_000_000);
        assert_eq!(decoded.end_timestamp(), 1_700_000_180_000);
        assert_eq!(decoded.reason_end(), "endplay");
        assert_eq!(decoded.parent_playback_id(), &[0; 16]);
        assert_eq!(decoded.playback_id().len(), 16);
    }
}
