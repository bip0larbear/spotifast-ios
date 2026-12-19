//! Spotify session and player for the iPhone app.
//!
//! Phase 2: sign in with the sign-in handed over from Spotifast on the PC
//! (kept in the app's own folder afterwards), play a song by its link,
//! pause, resume and seek. Events go back to Swift through [`Listener`].

use std::path::PathBuf;
use std::sync::{Arc, Mutex};

use librespot_core::authentication::Credentials;
use librespot_core::cache::Cache;
use librespot_core::{Session, SessionConfig, SpotifyUri};
use librespot_playback::config::{Bitrate, PlayerConfig};
use librespot_playback::mixer::NoOpVolume;
use librespot_playback::player::{Player, PlayerEvent};

use crate::audio::{self, RingSink};

/// The desktop identity Spotifast's PC sign-in was made with; the handed-over
/// sign-in belongs to it.
const DESKTOP_CLIENT_ID: &str = "65b708073fc0480ea92a077233ca87bd";
/// Room for songs fetched ahead of time.
const AUDIO_CACHE_BYTES: u64 = 2 * 1024 * 1024 * 1024;

/// What happened, for the app's screen and the lock screen.
#[derive(uniffi::Enum, Clone, Debug)]
pub enum EngineEvent {
    SignedIn { username: String },
    SignInFailed { message: String },
    Loading { uri: String },
    Playing { uri: String, position_ms: u32 },
    Paused { uri: String, position_ms: u32 },
    Ended { uri: String },
    Unavailable { uri: String },
    Stopped,
}

/// Swift's side: told about every [`EngineEvent`].
#[uniffi::export(with_foreign)]
pub trait Listener: Send + Sync {
    fn on_event(&self, event: EngineEvent);
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum EngineError {
    #[error("{0}")]
    Failed(String),
}

fn failed(e: impl std::fmt::Display) -> EngineError {
    EngineError::Failed(e.to_string())
}

struct Live {
    session: Session,
    player: Arc<Player>,
}

/// One per app.
#[derive(uniffi::Object)]
pub struct Engine {
    runtime: tokio::runtime::Runtime,
    data_dir: PathBuf,
    listener: Arc<dyn Listener>,
    live: Mutex<Option<Live>>,
}

#[uniffi::export]
impl Engine {
    /// `data_dir`: the app's own folder for the sign-in and the song cache.
    #[uniffi::constructor]
    pub fn new(data_dir: String, listener: Arc<dyn Listener>) -> Result<Arc<Self>, EngineError> {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(failed)?;
        Ok(Arc::new(Self {
            runtime,
            data_dir: PathBuf::from(data_dir),
            listener,
            live: Mutex::new(None),
        }))
    }

    /// Whether a sign-in is saved on this phone.
    pub fn has_saved_sign_in(&self) -> bool {
        self.cache().ok().and_then(|c| c.credentials()).is_some()
    }

    /// Signs in with the JSON that Spotifast's `/api/pair` answers, and saves
    /// the sign-in on the phone.
    pub fn sign_in_with_pairing(&self, pairing_json: String) -> Result<(), EngineError> {
        let value: serde_json::Value = serde_json::from_str(&pairing_json).map_err(failed)?;
        if let Some(error) = value.get("error").and_then(|e| e.as_str()) {
            return Err(EngineError::Failed(error.to_owned()));
        }
        let credentials: Credentials =
            serde_json::from_value(value.get("credentials").cloned().unwrap_or(value))
                .map_err(|_| EngineError::Failed("That isn't a Spotifast set-up link's answer".into()))?;
        self.start(credentials);
        Ok(())
    }

    /// Signs in with the sign-in saved on this phone.
    pub fn sign_in_saved(&self) -> Result<(), EngineError> {
        let credentials = self
            .cache()?
            .credentials()
            .ok_or_else(|| EngineError::Failed("No sign-in saved yet".into()))?;
        self.start(credentials);
        Ok(())
    }

    /// Plays a song from a Spotify link (`https://open.spotify.com/track/…`)
    /// or URI (`spotify:track:…`), from `position_ms`.
    pub fn play(&self, link: String, position_ms: u32) -> Result<(), EngineError> {
        let uri = SpotifyUri::from_uri(&to_uri(&link)).map_err(|_| EngineError::Failed("That isn't a Spotify song link".into()))?;
        let live = self.live.lock().map_err(failed)?;
        let live = live.as_ref().ok_or_else(|| EngineError::Failed("Not signed in yet".into()))?;
        audio::flush();
        live.player.load(uri, true, position_ms);
        Ok(())
    }

    pub fn pause(&self) {
        self.with_player(|p| p.pause());
    }

    pub fn resume(&self) {
        self.with_player(|p| p.play());
    }

    pub fn seek(&self, position_ms: u32) {
        audio::flush();
        self.with_player(|p| p.seek(position_ms));
    }

    /// Frames decoded but not heard yet, so Swift can tell the position heard.
    pub fn queued_frames(&self) -> u64 {
        audio::queued_frames()
    }

    /// Frames iOS has played since the last song change, seek or skip.
    pub fn played_frames(&self) -> u64 {
        audio::played_frames()
    }

    pub fn username(&self) -> Option<String> {
        let live = self.live.lock().ok()?;
        live.as_ref().map(|l| l.session.username())
    }
}

impl Engine {
    fn cache(&self) -> Result<Cache, EngineError> {
        Cache::new(
            Some(self.data_dir.join("sign-in")),
            None,
            Some(self.data_dir.join("songs")),
            Some(AUDIO_CACHE_BYTES),
        )
        .map_err(failed)
    }

    fn with_player(&self, f: impl FnOnce(&Player)) {
        if let Ok(live) = self.live.lock() {
            if let Some(live) = live.as_ref() {
                f(&live.player);
            }
        }
    }

    fn start(&self, credentials: Credentials) {
        // librespot's session and player need to be made inside the runtime.
        let _guard = self.runtime.enter();
        let cache = match self.cache() {
            Ok(cache) => cache,
            Err(e) => {
                self.listener.on_event(EngineEvent::SignInFailed { message: e.to_string() });
                return;
            }
        };
        if let Ok(mut live) = self.live.lock() {
            if let Some(old) = live.take() {
                audio::stop_waiting();
                old.player.stop();
                old.session.shutdown();
            }
        }
        let config = SessionConfig {
            client_id: DESKTOP_CLIENT_ID.to_owned(),
            ..SessionConfig::default()
        };
        let session = Session::new(config, Some(cache));
        let listener = Arc::clone(&self.listener);
        let player_config = PlayerConfig {
            bitrate: Bitrate::Bitrate320,
            gapless: true,
            ..PlayerConfig::default()
        };
        let player = Player::new(player_config, session.clone(), Box::new(NoOpVolume), || {
            Box::new(RingSink::new())
        });
        let mut events = player.get_player_event_channel();
        let forward = Arc::clone(&listener);
        self.runtime.spawn(async move {
            while let Some(event) = events.recv().await {
                if let Some(event) = translate(event) {
                    forward.on_event(event);
                }
            }
        });
        if let Ok(mut live) = self.live.lock() {
            *live = Some(Live { session: session.clone(), player });
        }
        self.runtime.spawn(async move {
            match session.connect(credentials, true).await {
                Ok(()) => listener.on_event(EngineEvent::SignedIn { username: session.username() }),
                Err(e) => listener.on_event(EngineEvent::SignInFailed { message: e.to_string() }),
            }
        });
    }
}

fn translate(event: PlayerEvent) -> Option<EngineEvent> {
    Some(match event {
        PlayerEvent::Loading { track_id, .. } => EngineEvent::Loading { uri: track_id.to_uri() },
        PlayerEvent::Playing { track_id, position_ms, .. } => EngineEvent::Playing {
            uri: track_id.to_uri(),
            position_ms,
        },
        PlayerEvent::Paused { track_id, position_ms, .. } => EngineEvent::Paused {
            uri: track_id.to_uri(),
            position_ms,
        },
        PlayerEvent::EndOfTrack { track_id, .. } => EngineEvent::Ended { uri: track_id.to_uri() },
        PlayerEvent::Unavailable { track_id, .. } => EngineEvent::Unavailable { uri: track_id.to_uri() },
        PlayerEvent::Stopped { .. } => EngineEvent::Stopped,
        _ => return None,
    })
}

/// `https://open.spotify.com/track/ID?si=…` (also `/intl-xx/track/`) to
/// `spotify:track:ID`; a URI passes through.
fn to_uri(link: &str) -> String {
    let link = link.trim();
    if link.starts_with("spotify:") {
        return link.to_owned();
    }
    let path = link.split(['?', '#']).next().unwrap_or(link);
    let parts: Vec<&str> = path.split('/').filter(|p| !p.is_empty()).collect();
    for kind in ["track", "episode"] {
        if let Some(i) = parts.iter().position(|p| *p == kind) {
            if let Some(id) = parts.get(i + 1) {
                return format!("spotify:{kind}:{id}");
            }
        }
    }
    link.to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    struct Quiet;
    impl Listener for Quiet {
        fn on_event(&self, _event: EngineEvent) {}
    }

    /// The phase 2 crash: tapping Sign in built the session outside the
    /// engine's runtime, which librespot needs, and the app aborted.
    #[test]
    fn signing_in_from_swift_does_not_crash() {
        let dir = std::env::temp_dir().join(format!("spotifast-core-{}", std::process::id()));
        let engine = Engine::new(dir.to_string_lossy().into_owned(), Arc::new(Quiet)).unwrap();
        let pairing = r#"{"credentials":{"username":"someone","auth_type":1,"auth_data":"AAAA"}}"#;
        engine.sign_in_with_pairing(pairing.into()).unwrap();
        assert!(engine.username().is_some() || engine.live.lock().unwrap().is_some());
        let _ = std::fs::remove_dir_all(dir);
    }

    #[test]
    fn song_links_become_uris() {
        assert_eq!(to_uri("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=abc"), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
        assert_eq!(to_uri("https://open.spotify.com/intl-de/track/4uLU6hMCjMI75M1A2tKUQC"), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
        assert_eq!(to_uri(" spotify:track:4uLU6hMCjMI75M1A2tKUQC "), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
    }
}
