//! Spotify session and player for the iPhone app.
//!
//! Phase 2: sign in with the sign-in handed over from Spotifast on the PC
//! (kept in the app's own folder afterwards), play a song by its link,
//! pause, resume and seek. Events go back to Swift through [`Listener`].

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use librespot_core::authentication::Credentials;
use librespot_core::cache::Cache;
use librespot_core::{Session, SessionConfig, SpotifyUri};
use librespot_playback::config::{Bitrate, NormalisationMethod, PlayerConfig};
use librespot_playback::mixer::NoOpVolume;
use librespot_playback::player::{Player, PlayerEvent};

use crate::audio::{self, RingSink};
use crate::presence::{Presence, Remote};
use librespot_oauth::DeviceAuthClientBuilder;

/// The desktop identity Spotifast's PC sign-in was made with; the handed-over
/// sign-in belongs to it.
const DESKTOP_CLIENT_ID: &str = "65b708073fc0480ea92a077233ca87bd";
/// How long signing in may take before the app says so.
const SIGN_IN_TIMEOUT: std::time::Duration = std::time::Duration::from_secs(30);
/// What happened, for the app's screen and the lock screen.
#[derive(uniffi::Record, Clone, Debug)]
pub struct SongArtist {
    pub id: String,
    pub name: String,
}

#[derive(uniffi::Enum, Clone, Debug)]
pub enum EngineEvent {
    SignedIn { username: String },
    SignInFailed { message: String },
    Loading { uri: String },
    Playing { uri: String, position_ms: u32 },
    Paused { uri: String, position_ms: u32 },
    /// Where the song is now, after a seek or a correction.
    Position { uri: String, position_ms: u32 },
    /// What the song is, for the screen and the lock screen.
    Track {
        uri: String,
        title: String,
        artist: String,
        album: String,
        duration_ms: u32,
        cover_url: Option<String>,
        /// The pages it links to; none for an episode.
        album_id: Option<String>,
        artists: Vec<SongArtist>,
        explicit: bool,
    },
    Ended { uri: String },
    Unavailable { uri: String },
    Stopped,
    /// Spotify closed the connection (network change, idle); sign in again.
    Disconnected,
    /// A song's real waveform has been measured; read it with `waveform(uri)`.
    Waveform { uri: String },
    /// Spotify Connect: another Spotify app sent a song to "Spotifast";
    /// play it for real from this spot.
    ConnectPlay { uri: String, position_ms: u32 },
    /// Spotify Connect: the song was taken to another device, or paused
    /// from there.
    ConnectPause { uri: String, position_ms: u32 },
    /// Spotify Connect is up: tell it what's playing now.
    ConnectReady,
    /// Spotify Connect: what another device is playing, live (`device`
    /// empty: nothing is playing anywhere).
    ConnectElsewhere {
        device: String,
        uri: String,
        context_uri: String,
        position_ms: u32,
        duration_ms: u32,
        playing: bool,
        shuffle: bool,
        repeat: bool,
    },
}

/// Swift's side: told about every [`EngineEvent`].
#[uniffi::export(with_foreign)]
pub trait Listener: Send + Sync {
    fn on_event(&self, event: EngineEvent);
}

/// Signing in on the phone itself: the code to approve at Spotify's pairing
/// page, and that page with the code filled in.
#[derive(uniffi::Record, Clone, Debug)]
pub struct PhoneSignIn {
    pub code: String,
    pub url: String,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum EngineError {
    #[error("{0}")]
    Failed(String),
}

/// The nearest size Spotify keeps songs in.
fn bitrate(kbps: u32) -> Bitrate {
    match kbps {
        0..=96 => Bitrate::Bitrate96,
        97..=160 => Bitrate::Bitrate160,
        _ => Bitrate::Bitrate320,
    }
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
    /// Songs and waveforms, in a folder iOS may empty when the phone is full.
    cache_dir: PathBuf,
    /// Room for songs, in bytes; the least recently played go first.
    cache_limit: AtomicU64,
    /// What to ask Spotify for, in kbps.
    quality: AtomicU32,
    leveling: AtomicBool,
    listener: Arc<dyn Listener>,
    live: Mutex<Option<Live>>,
    /// Counts sign-ins, so a watcher of an old session stays quiet.
    generation: Arc<AtomicU64>,
    /// Counts players: one outlives a dropped connection.
    player_generation: Arc<AtomicU64>,
    /// The last sign-in kept the player, so its song plays on.
    kept_player: AtomicBool,
    /// Why the last connection went, for the log.
    last_drop: Arc<Mutex<String>>,
    /// "Spotifast" in Spotify's device list, when on.
    presence: Arc<Mutex<Option<Arc<Presence>>>>,
    /// Whether to show up in Spotify's device list (a setting).
    connect_on: Arc<AtomicBool>,
    /// Waiting for the owner to approve a sign-in at Spotify's pairing page.
    phone_sign_in: Mutex<Option<tokio::task::JoinHandle<()>>>,
    /// How Spotifast is named in Spotify's device list, and whether it's an iPad.
    connect_name: Arc<Mutex<(String, bool)>>,
    /// The playlist, album or artist the next song is played from.
    play_context: Mutex<Option<String>>,
}

#[uniffi::export]
impl Engine {
    /// `data_dir`: the app's own folder for the sign-in. `cache_dir`: its
    /// folder in Caches, for up to `cache_limit` bytes of songs.
    #[uniffi::constructor]
    pub fn new(data_dir: String, cache_dir: String, cache_limit: u64, listener: Arc<dyn Listener>) -> Result<Arc<Self>, EngineError> {
        note_panics(PathBuf::from(&cache_dir).join("last-panic.txt"));
        fetch_ahead();
        let (data_dir, cache_dir) = (PathBuf::from(data_dir), PathBuf::from(cache_dir));
        move_old_cache(&data_dir, &cache_dir);
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .map_err(failed)?;
        let waves = listener.clone();
        librespot_playback::waveform::set_sink(cache_dir.join("waveforms"), move |uri| {
            waves.on_event(EngineEvent::Waveform { uri })
        });
        Ok(Arc::new(Self {
            runtime,
            data_dir,
            cache_dir,
            cache_limit: AtomicU64::new(cache_limit),
            quality: AtomicU32::new(320),
            leveling: AtomicBool::new(false),
            listener,
            live: Mutex::new(None),
            generation: Arc::new(AtomicU64::new(0)),
            player_generation: Arc::new(AtomicU64::new(0)),
            kept_player: AtomicBool::new(false),
            last_drop: Arc::new(Mutex::new(String::new())),
            presence: Arc::new(Mutex::new(None)),
            connect_on: Arc::new(AtomicBool::new(true)),
            phone_sign_in: Mutex::new(None),
            connect_name: Arc::new(Mutex::new(("Spotifast iPhone".to_owned(), false))),
            play_context: Mutex::new(None),
        }))
    }

    /// Whether a sign-in is saved on this phone.
    pub fn has_saved_sign_in(&self) -> bool {
        self.sign_in_cache().ok().and_then(|c| c.credentials()).is_some()
    }

    /// A new size for the song cache, at once: the least recently played songs
    /// over it are removed. Deletes files, so not for the main thread.
    pub fn set_cache_limit(&self, bytes: u64) {
        self.cache_limit.store(bytes, Ordering::SeqCst);
        self.trim(bytes);
    }

    /// The quality of the songs loaded from now on: 96, 160 or 320 kbps.
    pub fn set_quality(&self, kbps: u32) {
        if self.quality.swap(kbps, Ordering::SeqCst) != kbps {
            self.with_player(|p| p.set_bitrate(bitrate(kbps)));
        }
    }

    /// The phone moved to another network. What is being downloaded goes on
    /// over that one, instead of waiting for connections that are gone.
    pub fn network_changed(&self) {
        librespot_core::network::changed();
    }

    /// Brings loud songs down to one level, by the loudness Spotify measured
    /// for each. On from the next song, off at once.
    pub fn set_leveling(&self, on: bool) {
        if self.leveling.swap(on, Ordering::SeqCst) != on {
            self.with_player(|p| p.set_normalisation(on));
        }
    }

    /// Removes every cached song and waveform. The sign-in stays, and the
    /// song playing carries on. Not for the main thread.
    pub fn clear_cache(&self) {
        self.trim(0);
        self.trim(self.cache_limit.load(Ordering::SeqCst));
        for file in std::fs::read_dir(self.cache_dir.join("waveforms")).into_iter().flatten().flatten() {
            let _ = std::fs::remove_file(file.path());
        }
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

    /// Signs in on the phone alone, without the computer: asks Spotify for a
    /// code, which the owner approves at Spotify's own pairing page (they type
    /// their password there, never here). Spotifast waits for the approval,
    /// then signs in and saves the sign-in like the set-up link does.
    /// A failure or a code that ran out comes back as `SignInFailed`.
    pub fn start_phone_sign_in(self: Arc<Self>) -> Result<PhoneSignIn, EngineError> {
        self.cancel_phone_sign_in();
        let client = DeviceAuthClientBuilder::new(DESKTOP_CLIENT_ID, vec!["streaming"])
            .build()
            .map_err(failed)?;
        let auth = self
            .runtime
            .block_on(async { tokio::time::timeout(SIGN_IN_TIMEOUT, client.request_device_code_async()).await })
            .map_err(|_| EngineError::Failed("Spotify didn't answer. Check the connection and try again.".into()))?
            .map_err(failed)?;
        let shown = PhoneSignIn { code: auth.user_code().to_owned(), url: auth.url().to_owned() };
        let engine = Arc::clone(&self);
        let task = self.runtime.spawn(async move {
            match client.poll_for_token_async(&auth).await {
                Ok(token) => engine.start(Credentials::with_access_token(token.access_token)),
                Err(e) => engine.listener.on_event(EngineEvent::SignInFailed { message: phone_sign_in_error(&e.to_string()) }),
            }
        });
        if let Ok(mut slot) = self.phone_sign_in.lock() {
            *slot = Some(task);
        }
        Ok(shown)
    }

    /// Stops waiting for a pairing-page approval (the sheet was closed).
    pub fn cancel_phone_sign_in(&self) {
        if let Some(task) = self.phone_sign_in.lock().ok().and_then(|mut t| t.take()) {
            task.abort();
        }
    }

    /// Signs in with the sign-in saved on this phone.
    pub fn sign_in_saved(&self) -> Result<(), EngineError> {
        let credentials = self
            .sign_in_cache()?
            .credentials()
            .ok_or_else(|| EngineError::Failed("No sign-in saved yet".into()))?;
        self.start(credentials);
        Ok(())
    }

    /// Plays a song from a Spotify link (`https://open.spotify.com/track/…`)
    /// or URI (`spotify:track:…`), from `position_ms`.
    pub fn play(&self, link: String, position_ms: u32) -> Result<(), EngineError> {
        self.start_song(link, position_ms, false)
    }

    /// The next song, over what is still to be heard of this one.
    pub fn play_over(&self, link: String, position_ms: u32) -> Result<(), EngineError> {
        self.start_song(link, position_ms, true)
    }

    /// Spotify's own lyrics for a song, as the JSON its apps read, or `None`
    /// when it has none. `cover` is the album cover's image id (the end of its
    /// i.scdn.co link); Spotify answers 404 without it.
    pub fn lyrics(&self, link: String, cover: String) -> Result<Option<String>, EngineError> {
        let session = {
            let live = self.live.lock().map_err(failed)?;
            live.as_ref().ok_or_else(|| EngineError::Failed("Not signed in yet".into()))?.session.clone()
        };
        let id = to_uri(&link).rsplit(':').next().unwrap_or_default().to_string();
        if id.is_empty() {
            return Ok(None);
        }
        let query = "format=json&vocalRemoval=false&market=from_token";
        let endpoint = if cover.is_empty() {
            format!("/color-lyrics/v2/track/{id}?{query}")
        } else {
            format!("/color-lyrics/v2/track/{id}/image/spotify:image:{cover}?{query}")
        };
        let answer = self.runtime.block_on(async {
            tokio::time::timeout(
                std::time::Duration::from_secs(10),
                session.spclient().request_as_json(&reqwest::Method::GET, &endpoint, None, None),
            )
            .await
        });
        match answer {
            Err(_) => Err(EngineError::Failed("Spotify lyrics timed out".into())),
            Ok(Ok(bytes)) => Ok(String::from_utf8(bytes.to_vec()).ok()),
            Ok(Err(error)) if error.kind == librespot_core::error::ErrorKind::NotFound => Ok(None),
            Ok(Err(error)) => Err(EngineError::Failed(format!("Spotify lyrics: {error}"))),
        }
    }

    /// Who wrote, played and made a song, as the JSON Spotify's apps read, or
    /// `None` when it has none.
    pub fn credits(&self, link: String) -> Result<Option<String>, EngineError> {
        let session = {
            let live = self.live.lock().map_err(failed)?;
            live.as_ref().ok_or_else(|| EngineError::Failed("Not signed in yet".into()))?.session.clone()
        };
        let id = to_uri(&link).rsplit(':').next().unwrap_or_default().to_string();
        if id.is_empty() {
            return Ok(None);
        }
        let endpoint = format!("/track-credits-view/v0/experimental/{id}/credits");
        let answer = self.runtime.block_on(async {
            tokio::time::timeout(
                std::time::Duration::from_secs(10),
                session.spclient().request_as_json(&reqwest::Method::GET, &endpoint, None, None),
            )
            .await
        });
        match answer {
            Err(_) => Err(EngineError::Failed("Spotify credits timed out".into())),
            Ok(Ok(bytes)) => Ok(String::from_utf8(bytes.to_vec()).ok()),
            Ok(Err(error)) if error.kind == librespot_core::error::ErrorKind::NotFound => Ok(None),
            Ok(Err(error)) => Err(EngineError::Failed(format!("Spotify credits: {error}"))),
        }
    }

    /// The song's Canvas (the short looping video Spotify's apps show behind
    /// Now Playing): its video link, or `None` when it has none. Asked the
    /// same way Spotify's own apps ask, so it may stop working if Spotify
    /// changes it; the app then just shows the cover.
    pub fn canvas(&self, link: String) -> Result<Option<String>, EngineError> {
        let session = {
            let live = self.live.lock().map_err(failed)?;
            live.as_ref().ok_or_else(|| EngineError::Failed("Not signed in yet".into()))?.session.clone()
        };
        let uri = SpotifyUri::from_uri(&to_uri(&link)).map_err(|e| EngineError::Failed(format!("Not a song link: {e}")))?;
        let answer = self.runtime.block_on(async {
            tokio::time::timeout(
                std::time::Duration::from_secs(10),
                session.spclient().get_metadata(librespot_protocol::extension_kind::ExtensionKind::CANVAS_V1, &uri),
            )
            .await
        });
        match answer {
            Err(_) => Err(EngineError::Failed("Spotify Canvas timed out".into())),
            Ok(Ok(bytes)) => Ok(canvas_url(&bytes)),
            // Spotify answers a song with no Canvas with an empty reply.
            Ok(Err(error))
                if error.kind == librespot_core::error::ErrorKind::NotFound
                    || error.to_string().contains("expected an entry") =>
            {
                Ok(None)
            }
            Ok(Err(error)) => Err(EngineError::Failed(format!("Spotify Canvas: {error}"))),
        }
    }

    /// Whether the connection to Spotify is up. False after Spotify drops it.
    /// How long each step of a song's last load took, for Settings.
    pub fn load_steps(&self, link: String) -> Option<String> {
        librespot_playback::player::load_steps(&to_uri(&link))
    }

    /// Spotify refused a song's key a moment ago, and the engine is waiting a
    /// few seconds before asking again.
    pub fn waiting_for_key(&self) -> bool {
        self.live
            .lock()
            .ok()
            .and_then(|live| live.as_ref().map(|l| l.session.audio_key().is_backing_off()))
            .unwrap_or(false)
    }

    /// Whether the last sign-in only replaced the connection, under a player
    /// that went on playing.
    pub fn kept_playing(&self) -> bool {
        self.kept_player.load(Ordering::SeqCst)
    }

    /// Why the last connection went, in a few words, never anything private.
    pub fn last_drop(&self) -> String {
        self.last_drop.lock().map(|d| d.clone()).unwrap_or_default()
    }

    pub fn is_connected(&self) -> bool {
        self.live
            .lock()
            .ok()
            .and_then(|live| live.as_ref().map(|l| !l.session.is_invalid()))
            .unwrap_or(false)
    }

    pub fn pause(&self) {
        self.with_player(|p| p.pause());
    }

    pub fn resume(&self) {
        self.with_player(|p| p.play());
    }

    pub fn seek(&self, position_ms: u32) {
        self.with_player(|p| {
            librespot_playback::player::move_asked();
            audio::flush();
            p.seek(position_ms);
        });
    }

    /// Starts fetching a song ahead, so the next one starts without a gap.
    pub fn preload(&self, link: String) {
        if let Ok(uri) = SpotifyUri::from_uri(&to_uri(&link)) {
            self.with_player(|p| p.preload(uri));
        }
    }

    /// Gets the starts of the songs after that too, so skipping is quick:
    /// about 128 KB each, nothing decoded.
    pub fn prefetch(&self, links: Vec<String>) {
        let uris = links.iter().filter_map(|l| SpotifyUri::from_uri(&to_uri(l)).ok()).collect();
        self.with_player(|p| p.prefetch(uris));
    }

    /// Frames decoded but not heard yet, so Swift can tell the position heard.
    pub fn queued_frames(&self) -> u64 {
        audio::queued_frames()
    }

    /// The name Spotify's device list shows ("Spotifast iPhone", or the
    /// owner's own), and whether to show an iPad. Restarts it if it's on.
    pub fn set_connect_name(&self, name: String, tablet: bool) {
        let changed = self
            .connect_name
            .lock()
            .map(|mut n| {
                let next = (name, tablet);
                let changed = *n != next;
                *n = next;
                changed
            })
            .unwrap_or(false);
        if changed {
            if self.stop_presence() {
                self.start_presence();
            }
        }
    }

    /// Shows Spotifast in Spotify's device list, or stops showing it.
    pub fn set_connect(&self, on: bool) {
        self.connect_on.store(on, Ordering::SeqCst);
        if on {
            self.start_presence();
        } else {
            self.stop_presence();
        }
    }

    /// The real player started or moved: Spotify's device list follows, with
    /// the playlist or album (`context_uri`) so the PC can carry on from it.
    pub fn connect_follow(&self, uri: String, context_uri: Option<String>, position_ms: u32, playing: bool) {
        if let Some(p) = self.presence() {
            let _guard = self.runtime.enter();
            p.follow(&uri, context_uri, position_ms, playing);
        }
    }

    pub fn connect_pause(&self, uri: String) {
        if let Some(p) = self.presence() {
            p.pause(&uri);
        }
    }

    pub fn connect_resume(&self, uri: String) {
        if let Some(p) = self.presence() {
            p.resume(&uri);
        }
    }

    pub fn connect_seek(&self, uri: String, position_ms: u32) {
        if let Some(p) = self.presence() {
            p.seek(&uri, position_ms);
        }
    }

    /// Shuffle and repeat as Spotifast has them, for the PC to show.
    pub fn connect_modes(&self, shuffle: bool, repeat_all: bool, repeat_one: bool) {
        if let Some(p) = self.presence() {
            p.modes(shuffle, repeat_all, repeat_one);
        }
    }

    /// The phone's volume, 0–1, for the PC's volume slider.
    pub fn connect_volume(&self, level: f32) {
        if let Some(p) = self.presence() {
            p.volume(level);
        }
    }

    /// The speed the music plays at, so the PC's progress keeps pace.
    pub fn connect_speed(&self, speed: f32) {
        Presence::set_speed(speed);
        librespot_core::listening::set_speed(speed);
    }

    /// A song the PC sent is playing for real now.
    pub fn connect_adopt(&self, uri: String) {
        if let Some(p) = self.presence() {
            p.adopt(&uri);
        }
    }

    /// Tells Spotify what was played here, for how long, so it counts for
    /// Wrapped and suggestions. Off unless asked for: Spotify has no official
    /// way for this, so it goes by its own apps' private messages.
    pub fn set_tell_plays(&self, on: bool) {
        librespot_core::listening::set_ahead(|| {
            std::time::Duration::from_millis(audio::queued_frames() * 1000 / u64::from(audio::RATE))
        });
        librespot_core::listening::set_reporting(on);
    }

    /// Plays Spotify took since the app opened.
    pub fn plays_told(&self) -> u64 {
        librespot_core::listening::told().0
    }

    /// Why the last play couldn't be told; empty when it went well.
    pub fn plays_problem(&self) -> String {
        librespot_core::listening::told().1
    }

    /// Accepted ones long enough for Spotify's Recently played.
    pub fn plays_long(&self) -> u64 {
        librespot_core::listening::long_ones()
    }

    /// What the log hasn't got yet about them: how each went, never which song.
    pub fn plays_notes(&self) -> Vec<String> {
        librespot_core::listening::take_notes()
    }

    /// Where the song about to play is played from.
    pub fn set_play_context(&self, uri: Option<String>) {
        if let Ok(mut context) = self.play_context.lock() {
            *context = uri;
        }
    }

    /// Times the sound ran dry mid-song and came back (not skips or seeks).
    pub fn gaps(&self) -> u64 {
        audio::gaps()
    }

    /// How long the last of those was silent.
    pub fn last_gap_ms(&self) -> u64 {
        audio::last_gap_ms()
    }

    /// Frames iOS has played since the last song change, seek or skip.
    pub fn played_frames(&self) -> u64 {
        audio::played_frames()
    }

    /// The saved sign-in as JSON, for the app to keep in the Keychain too:
    /// the Keychain outlives a reinstall, the app's folder doesn't.
    pub fn saved_sign_in(&self) -> Option<String> {
        let credentials = self.sign_in_cache().ok()?.credentials()?;
        serde_json::to_string(&serde_json::json!({ "credentials": credentials })).ok()
    }

    /// A song's real waveform (100 bars, 0–255), once it has been measured.
    pub fn waveform(&self, uri: String) -> Option<Vec<u8>> {
        let id = uri.rsplit(':').next()?;
        let track = librespot_core::SpotifyId::from_base62(id).ok()?;
        librespot_playback::waveform::stored(&track)
    }

    pub fn username(&self) -> Option<String> {
        let live = self.live.lock().ok()?;
        live.as_ref().map(|l| l.session.username())
    }
}

impl Engine {
    fn presence(&self) -> Option<Arc<Presence>> {
        self.presence.lock().ok()?.clone()
    }

    /// Starts "Spotifast" in Spotify's device list on a session of its own,
    /// with the saved sign-in. Quietly does nothing if it can't: the music
    /// doesn't depend on it.
    fn start_presence(&self) {
        if !self.connect_on.load(Ordering::SeqCst) || self.presence().is_some() {
            return;
        }
        let Some(credentials) = self.sign_in_cache().ok().and_then(|c| c.credentials()) else { return };
        let slot = Arc::clone(&self.presence);
        let listener = Arc::clone(&self.listener);
        let on = Arc::clone(&self.connect_on);
        let ready = Arc::clone(&self.listener);
        let (name, tablet) = self.connect_name.lock().map(|n| n.clone()).unwrap_or_default();
        self.runtime.spawn(async move {
            let report = move |remote: Remote| {
                listener.on_event(match remote {
                    Remote::Play { uri, position_ms } => EngineEvent::ConnectPlay { uri, position_ms },
                    Remote::Pause { uri, position_ms } => EngineEvent::ConnectPause { uri, position_ms },
                    Remote::Elsewhere(e) => EngineEvent::ConnectElsewhere {
                        device: e.device,
                        uri: e.uri,
                        context_uri: e.context_uri,
                        position_ms: e.position_ms,
                        duration_ms: e.duration_ms,
                        playing: e.playing,
                        shuffle: e.shuffle,
                        repeat: e.repeat,
                    },
                })
            };
            let started = tokio::time::timeout(SIGN_IN_TIMEOUT, Presence::start(DESKTOP_CLIENT_ID.to_owned(), credentials, name, tablet, report)).await;
            if let Ok(Ok(presence)) = started {
                let presence = Arc::new(presence);
                match slot.lock() {
                    Ok(mut slot) if on.load(Ordering::SeqCst) && slot.is_none() => {
                        *slot = Some(presence);
                        // Started after the song: let the app tell it what's playing.
                        ready.on_event(EngineEvent::ConnectReady);
                    }
                    _ => presence.stop(),
                }
            }
        });
    }

    /// Whether there was one to stop. Let go of on a thread of its own: it has
    /// a player too, and letting go of one waits for its loads.
    fn stop_presence(&self) -> bool {
        let Some(old) = self.presence.lock().ok().and_then(|mut p| p.take()) else { return false };
        old.stop();
        std::thread::spawn(move || drop(old));
        true
    }

    /// The saved sign-in alone, without going through the songs.
    fn sign_in_cache(&self) -> Result<Cache, EngineError> {
        Cache::new(Some(self.data_dir.join("sign-in")), None, None, None).map_err(failed)
    }

    fn cache(&self) -> Result<Cache, EngineError> {
        Cache::new(
            Some(self.data_dir.join("sign-in")),
            None,
            Some(self.cache_dir.join("songs")),
            Some(self.cache_limit.load(Ordering::SeqCst)),
        )
        .map_err(failed)
    }

    /// Cuts the song cache down to `bytes`: the running session's, which keeps
    /// its own count, or the folder's when signed out.
    fn trim(&self, bytes: u64) {
        let session = self.live.lock().ok().and_then(|live| live.as_ref().map(|l| l.session.clone()));
        let result = match session.as_ref().and_then(|s| s.cache()) {
            Some(cache) => cache.set_size_limit(bytes),
            None => Cache::new(None, None, Some(self.cache_dir.join("songs")), Some(bytes)).map(|_| ()),
        };
        if let Err(e) = result {
            log::warn!("Song cache: {e}");
        }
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
        let generation = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        let cache = match self.cache() {
            Ok(cache) => cache,
            Err(e) => {
                self.listener.on_event(EngineEvent::SignInFailed { message: e.to_string() });
                return;
            }
        };
        self.stop_presence();
        let mut kept = None;
        if let Ok(mut live) = self.live.lock() {
            if let Some(old) = live.take() {
                // Only the connection went: the song playing comes from
                // Spotify's file servers and doesn't need it. It plays on,
                // and the player gets the new connection once it's up.
                if old.session.is_invalid() && !old.player.is_invalid() {
                    kept = Some(old.player);
                } else {
                audio::stop_waiting();
                old.player.stop();
                old.session.shutdown();
                // Letting go of a player waits for its thread, seconds when
                // its download has died. This runs on the app's main thread,
                // so that would freeze the screen.
                std::thread::spawn(move || drop(old));
                }
            }
        }
        self.kept_player.store(kept.is_some(), Ordering::SeqCst);
        let config = SessionConfig {
            client_id: DESKTOP_CLIENT_ID.to_owned(),
            ..SessionConfig::default()
        };
        let session = Session::new(config, Some(cache));
        let listener = Arc::clone(&self.listener);
        let watch = Arc::clone(&self.generation);
        let player = kept.clone().unwrap_or_else(|| self.new_player(&session));
        if let Ok(mut live) = self.live.lock() {
            *live = Some(Live { session: session.clone(), player: Arc::clone(&player) });
        }
        let last_drop = Arc::clone(&self.last_drop);
        let player = Arc::downgrade(&player);
        self.runtime.spawn(async move {
            // The connect runs in a task of its own so that a panic inside
            // librespot comes back here as an error instead of leaving the
            // app on "Signing in…" for good; the timeout covers a stall.
            let connecting = session.clone();
            let task = tokio::spawn(async move { connecting.connect(credentials, true).await });
            let event = match tokio::time::timeout(SIGN_IN_TIMEOUT, task).await {
                Ok(Ok(Ok(()))) => EngineEvent::SignedIn { username: session.username() },
                Ok(Ok(Err(e))) => EngineEvent::SignInFailed { message: e.to_string() },
                Ok(Err(e)) => EngineEvent::SignInFailed { message: format!("the engine broke while signing in ({})", panic_text(e)) },
                Err(_) => EngineEvent::SignInFailed {
                    message: format!("Spotify didn't answer in {} seconds. Check the phone's internet and try again.", SIGN_IN_TIMEOUT.as_secs()),
                },
            };
            let connected = matches!(event, EngineEvent::SignedIn { .. });
            if watch.load(Ordering::SeqCst) == generation {
                if connected {
                    if let Some(player) = player.upgrade() {
                        player.set_session(session.clone());
                        // Never let go of it here: that waits for its thread.
                        std::thread::spawn(move || drop(player));
                    }
                } else {
                    // Not up: the next try must see it as down and keep the
                    // player again.
                    session.shutdown();
                }
            }
            listener.on_event(event);
            // Watch for Spotify dropping the connection, so the app can sign
            // in again instead of sitting dead.
            while connected && watch.load(Ordering::SeqCst) == generation {
                tokio::time::sleep(std::time::Duration::from_secs(3)).await;
                if session.is_invalid() {
                    if watch.load(Ordering::SeqCst) == generation {
                        if let Ok(mut why) = last_drop.lock() {
                            *why = session.lost_reason();
                        }
                        listener.on_event(EngineEvent::Disconnected);
                    }
                    break;
                }
            }
        });
    }

    fn start_song(&self, link: String, position_ms: u32, over: bool) -> Result<(), EngineError> {
        let uri = SpotifyUri::from_uri(&to_uri(&link)).map_err(|_| EngineError::Failed("That isn't a Spotify song link".into()))?;
        let live = self.live.lock().map_err(failed)?;
        let live = live.as_ref().ok_or_else(|| EngineError::Failed("Not signed in yet".into()))?;
        librespot_playback::player::move_asked();
        if over { audio::fade_over() } else { audio::flush() }
        let from = self.play_context.lock().ok().and_then(|c| c.clone());
        live.player.load_with_context(uri, true, position_ms, from);
        Ok(())
    }

    /// A player on `session`, passing its events to the app until the next one.
    fn new_player(&self, session: &Session) -> Arc<Player> {
        let generation = self.player_generation.fetch_add(1, Ordering::SeqCst) + 1;
        let player_config = PlayerConfig {
            bitrate: bitrate(self.quality.load(Ordering::SeqCst)),
            gapless: true,
            normalisation: self.leveling.load(Ordering::SeqCst),
            // Never boosts, so it can't distort and costs next to nothing.
            normalisation_method: NormalisationMethod::Basic,
            ..PlayerConfig::default()
        };
        let player = Player::new(player_config, session.clone(), Box::new(NoOpVolume), || {
            Box::new(RingSink::new())
        });
        let mut events = player.get_player_event_channel();
        let forward = Arc::clone(&self.listener);
        let player_watch = Arc::clone(&self.player_generation);
        self.runtime.spawn(async move {
            // Each load starts a new play request. Events of an older one (a
            // song that ended just as another was tapped) must not act on the
            // new song, so they are dropped.
            let mut latest = 0u64;
            while let Some(event) = events.recv().await {
                // A player being replaced (signing in again) says "stopped"
                // last. Passed on, the app took it for the music stopping.
                if player_watch.load(Ordering::SeqCst) != generation {
                    break;
                }
                if let PlayerEvent::PlayRequestIdChanged { play_request_id } = &event {
                    latest = *play_request_id;
                    continue;
                }
                if request_id(&event).is_some_and(|id| id < latest) {
                    continue;
                }
                if let Some(event) = translate(event) {
                    forward.on_event(event);
                }
            }
            // The player broke down (it isn't being replaced by a new
            // sign-in): signing in again makes a new one.
            if player_watch.load(Ordering::SeqCst) == generation {
                forward.on_event(EngineEvent::Disconnected);
            }
        });
        player
    }
}

fn panic_text(e: tokio::task::JoinError) -> String {
    match e.try_into_panic() {
        Ok(p) => p
            .downcast_ref::<String>()
            .cloned()
            .or_else(|| p.downcast_ref::<&str>().map(|s| s.to_string()))
            .unwrap_or_else(|| "unknown".into()),
        Err(e) => e.to_string(),
    }
}

/// Which play request (load command) an event belongs to, when it says.
fn request_id(event: &PlayerEvent) -> Option<u64> {
    match event {
        PlayerEvent::Stopped { play_request_id, .. }
        | PlayerEvent::Loading { play_request_id, .. }
        | PlayerEvent::Playing { play_request_id, .. }
        | PlayerEvent::Paused { play_request_id, .. }
        | PlayerEvent::EndOfTrack { play_request_id, .. }
        | PlayerEvent::Unavailable { play_request_id, .. }
        | PlayerEvent::PositionCorrection { play_request_id, .. }
        | PlayerEvent::Seeked { play_request_id, .. } => Some(*play_request_id),
        _ => None,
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
        PlayerEvent::Seeked { track_id, position_ms, .. }
        | PlayerEvent::PositionCorrection { track_id, position_ms, .. } => EngineEvent::Position {
            uri: track_id.to_uri(),
            position_ms,
        },
        PlayerEvent::TrackChanged { audio_item } => describe(&audio_item),
        PlayerEvent::EndOfTrack { track_id, .. } => EngineEvent::Ended { uri: track_id.to_uri() },
        PlayerEvent::Unavailable { track_id, .. } => EngineEvent::Unavailable { uri: track_id.to_uri() },
        PlayerEvent::Stopped { .. } => EngineEvent::Stopped,
        _ => return None,
    })
}

fn describe(item: &librespot_metadata::audio::AudioItem) -> EngineEvent {
    use librespot_metadata::audio::UniqueFields;
    let (artist, album) = match &item.unique_fields {
        UniqueFields::Track { artists, album, .. } => (
            artists.iter().map(|a| a.name.as_str()).collect::<Vec<_>>().join(", "),
            album.clone(),
        ),
        UniqueFields::Episode { show_name, .. } => (show_name.clone(), show_name.clone()),
        UniqueFields::Local { artists, album, .. } => {
            (artists.clone().unwrap_or_default(), album.clone().unwrap_or_default())
        }
    };
    let (album_id, artists) = match &item.unique_fields {
        UniqueFields::Track { artists, album_id, .. } => (
            Some(album_id.to_id()).filter(|id| !id.is_empty()),
            artists
                .iter()
                .map(|a| SongArtist { id: a.id.to_id(), name: a.name.clone() })
                .filter(|a| !a.id.is_empty())
                .collect(),
        ),
        _ => (None, Vec::new()),
    };
    EngineEvent::Track {
        uri: item.uri.clone(),
        title: item.name.clone(),
        artist,
        album,
        duration_ms: item.duration_ms,
        cover_url: item.covers.iter().max_by_key(|c| c.width).map(|c| c.url.clone()),
        album_id,
        artists,
        explicit: item.is_explicit,
    }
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

/// Builds before 22 Dec 2026 kept songs beside the sign-in, where iOS counts
/// them as the app's documents and never clears them: moves them over.
fn move_old_cache(data_dir: &std::path::Path, cache_dir: &std::path::Path) {
    let _ = std::fs::create_dir_all(cache_dir);
    for name in ["songs", "waveforms"] {
        let (old, new) = (data_dir.join(name), cache_dir.join(name));
        if old.is_dir() && (new.exists() || std::fs::rename(&old, &new).is_err()) {
            let _ = std::fs::remove_dir_all(&old);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Songs saved by an older build move to Caches, the least recently
    /// played go first when over the limit, and clearing keeps the sign-in.
    #[test]
    fn the_song_cache_moves_shrinks_and_clears() {
        let root = std::env::temp_dir().join(format!("spotifast-cache-{}", std::process::id()));
        let (data, cache) = (root.join("data"), root.join("cache"));
        std::fs::create_dir_all(data.join("songs/ab")).unwrap();
        std::fs::create_dir_all(data.join("sign-in")).unwrap();
        std::fs::write(data.join("sign-in/credentials.json"), "{}").unwrap();
        for age in 1..=4u64 {
            let file = std::fs::File::create(data.join(format!("songs/ab/{age}"))).unwrap();
            file.set_len(1000).unwrap();
            let when = std::time::SystemTime::now() - std::time::Duration::from_secs(age * 3600);
            file.set_times(std::fs::FileTimes::new().set_accessed(when).set_modified(when)).unwrap();
        }
        let engine = Engine::new(
            data.to_string_lossy().into_owned(), cache.to_string_lossy().into_owned(), 10_000, Arc::new(Quiet),
        ).unwrap();
        let left = || -> Vec<bool> { (1..=4).map(|n| cache.join(format!("songs/ab/{n}")).exists()).collect() };
        assert!(!data.join("songs").exists(), "songs were left where iOS can't clear them");
        assert_eq!(left(), [true; 4]);
        engine.set_cache_limit(2500);
        assert_eq!(left(), [true, true, false, false], "the oldest should go first");
        std::fs::write(cache.join("waveforms/x.wave"), "x").unwrap();
        engine.clear_cache();
        assert_eq!(left(), [false; 4]);
        assert!(!cache.join("waveforms/x.wave").exists());
        assert!(data.join("sign-in/credentials.json").exists(), "clearing the cache lost the sign-in");
        let _ = std::fs::remove_dir_all(root);
    }

    struct Quiet;
    impl Listener for Quiet {
        fn on_event(&self, _event: EngineEvent) {}
    }

    /// The phase 2 crash: tapping Sign in built the session outside the
    /// engine's runtime, which librespot needs, and the app aborted.
    #[test]
    fn signing_in_from_swift_does_not_crash() {
        let _turn = audio::TURN.lock().unwrap_or_else(|e| e.into_inner());
        let dir = std::env::temp_dir().join(format!("spotifast-core-{}", std::process::id()));
        let engine = Engine::new(dir.to_string_lossy().into_owned(), dir.join("cache").to_string_lossy().into_owned(), 1 << 30, Arc::new(Quiet)).unwrap();
        let pairing = r#"{"credentials":{"username":"someone","auth_type":1,"auth_data":"AAAA"}}"#;
        engine.sign_in_with_pairing(pairing.into()).unwrap();
        assert!(engine.username().is_some() || engine.live.lock().unwrap().is_some());
        let _ = std::fs::remove_dir_all(dir);
    }

    /// A dropped connection is replaced under the player, which plays on; a
    /// working one (a new sign-in) brings a new player.
    #[test]
    fn a_dropped_connection_keeps_the_player() {
        let _turn = audio::TURN.lock().unwrap_or_else(|e| e.into_inner());
        let dir = std::env::temp_dir().join(format!("spotifast-keep-{}", std::process::id()));
        let engine = Engine::new(dir.to_string_lossy().into_owned(), dir.join("cache").to_string_lossy().into_owned(), 1 << 30, Arc::new(Quiet)).unwrap();
        let pairing = r#"{"credentials":{"username":"someone","auth_type":1,"auth_data":"AAAA"}}"#;
        let player = || Arc::as_ptr(&engine.live.lock().unwrap().as_ref().unwrap().player);
        engine.sign_in_with_pairing(pairing.into()).unwrap();
        let first = player();
        assert!(!engine.kept_playing());
        engine.live.lock().unwrap().as_ref().unwrap().session.shutdown();
        engine.sign_in_with_pairing(pairing.into()).unwrap();
        assert!(engine.kept_playing());
        assert_eq!(player(), first, "the song stopped for a dropped connection");
        let _ = std::fs::remove_dir_all(dir);
    }

    struct Print;
    impl log::Log for Print {
        fn enabled(&self, _: &log::Metadata) -> bool { true }
        fn log(&self, r: &log::Record) {
            if r.target().starts_with("librespot") { eprintln!("{} {} {}", r.level(), r.target(), r.args()); }
        }
        fn flush(&self) {}
    }
    struct Shout(std::sync::mpsc::Sender<EngineEvent>);
    impl Listener for Shout {
        fn on_event(&self, event: EngineEvent) { let _ = self.0.send(event); }
    }

    /// Signs in for real with a hand-over saved in SPOTIFAST_PAIR_FILE.
    #[test]
    #[ignore]
    fn real_sign_in() {
        let _ = log::set_logger(&Print).map(|()| log::set_max_level(log::LevelFilter::Debug));
        let json = std::fs::read_to_string(std::env::var("SPOTIFAST_PAIR_FILE").unwrap()).unwrap();
        let dir = std::env::temp_dir().join(format!("spotifast-real-{}", std::process::id()));
        let (tx, rx) = std::sync::mpsc::channel();
        let engine = Engine::new(dir.to_string_lossy().into_owned(), dir.join("cache").to_string_lossy().into_owned(), 1 << 30, Arc::new(Shout(tx))).unwrap();
        engine.sign_in_with_pairing(json).unwrap();
        let got = rx.recv_timeout(std::time::Duration::from_secs(40));
        if matches!(got, Ok(EngineEvent::SignedIn { .. })) {
            engine.play("spotify:track:4uLU6hMCjMI75M1A2tKUQC".into(), 0).unwrap();
            let deadline = std::time::Instant::now() + std::time::Duration::from_secs(30);
            while engine.queued_frames() == 0 && std::time::Instant::now() < deadline {
                std::thread::sleep(std::time::Duration::from_millis(200));
            }
            while let Ok(event) = rx.try_recv() {
                eprintln!("EVENT {event:?}");
            }
            eprintln!("RESULT audio frames ready: {}", engine.queued_frames());
            let saved = engine.saved_sign_in();
            eprintln!("RESULT saved sign-in: {}", saved.is_some());
            if let Some(saved) = saved {
                // A fresh install signing in from the Keychain copy.
                let fresh = std::env::temp_dir().join(format!("spotifast-fresh-{}", std::process::id()));
                let (tx2, rx2) = std::sync::mpsc::channel();
                let again = Engine::new(fresh.to_string_lossy().into_owned(), fresh.join("cache").to_string_lossy().into_owned(), 1 << 30, Arc::new(Shout(tx2))).unwrap();
                again.sign_in_with_pairing(saved).unwrap();
                let got2 = rx2.recv_timeout(std::time::Duration::from_secs(40));
                eprintln!("RESULT keychain copy signs in: {:?}", matches!(got2, Ok(EngineEvent::SignedIn { .. })));
                let _ = std::fs::remove_dir_all(fresh);
            }
            // Nothing plays the ring here, so let the player thread go.
            audio::stop_waiting();
        }
        let _ = std::fs::remove_dir_all(&dir);
        match got {
            Ok(EngineEvent::SignedIn { .. }) => eprintln!("RESULT signed in"),
            Ok(EngineEvent::SignInFailed { message }) => eprintln!("RESULT failed: {message}"),
            Ok(other) => eprintln!("RESULT other: {other:?}"),
            Err(_) => eprintln!("RESULT no answer in 40 s"),
        }
    }

    #[test]
    fn song_links_become_uris() {
        assert_eq!(to_uri("https://open.spotify.com/track/4uLU6hMCjMI75M1A2tKUQC?si=abc"), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
        assert_eq!(to_uri("https://open.spotify.com/intl-de/track/4uLU6hMCjMI75M1A2tKUQC"), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
        assert_eq!(to_uri(" spotify:track:4uLU6hMCjMI75M1A2tKUQC "), "spotify:track:4uLU6hMCjMI75M1A2tKUQC");
    }
}


/// The `url` (field 2) of a Canvas record, read straight from its protobuf
/// bytes: the only field needed, so no generated code. Only an https link to
/// a video file is accepted.
fn canvas_url(bytes: &[u8]) -> Option<String> {
    fn varint(b: &[u8], i: &mut usize) -> Option<u64> {
        let mut v = 0u64;
        for shift in (0..64).step_by(7) {
            let byte = *b.get(*i)?;
            *i += 1;
            v |= u64::from(byte & 0x7f) << shift;
            if byte & 0x80 == 0 {
                return Some(v);
            }
        }
        None
    }
    let mut i = 0;
    while i < bytes.len() {
        let key = varint(bytes, &mut i)?;
        let (field, wire) = (key >> 3, key & 7);
        match wire {
            0 => {
                varint(bytes, &mut i)?;
            }
            1 => i += 8,
            5 => i += 4,
            2 => {
                let len = varint(bytes, &mut i)? as usize;
                let end = i.checked_add(len)?;
                let value = bytes.get(i..end)?;
                if field == 2 {
                    let url = std::str::from_utf8(value).ok()?;
                    let ok = url.starts_with("https://") && url.len() < 2048
                        && (url.ends_with(".mp4") || url.contains(".mp4?") || url.contains("/canvas/"));
                    return ok.then(|| url.to_string());
                }
                i = end;
            }
            _ => return None,
        }
    }
    None
}

#[cfg(test)]
mod phone_sign_in_tests {
    use super::phone_sign_in_error;

    #[test]
    fn failures_read_as_plain_words() {
        assert!(phone_sign_in_error("Server returned error response: access_denied").contains("turned down"));
        assert!(phone_sign_in_error("expired_token").contains("ran out"));
        assert!(phone_sign_in_error("connection reset").contains("Try again"));
    }
}

#[cfg(test)]
mod canvas_tests {
    use super::canvas_url;

    #[test]
    fn reads_the_video_link() {
        let url = b"https://canvaz.scdn.co/upload/artist/x/video/abc.cnvs.mp4";
        let mut bytes = vec![0x0a, 3, b'i', b'd', b'1', 0x12, url.len() as u8];
        bytes.extend_from_slice(url);
        bytes.extend_from_slice(&[0x20, 2]);
        assert_eq!(canvas_url(&bytes).as_deref(), Some(std::str::from_utf8(url).unwrap()));
    }

    #[test]
    fn ignores_junk_and_other_links() {
        assert_eq!(canvas_url(&[]), None);
        assert_eq!(canvas_url(&[0xff, 0xff]), None);
        let bad = b"http://example.com/x.mp4";
        let mut bytes = vec![0x12, bad.len() as u8];
        bytes.extend_from_slice(bad);
        assert_eq!(canvas_url(&bytes), None);
    }
}


/// Downloads songs further ahead than librespot's default (5 seconds), so a
/// slow patch of signal (a lift, a train, switching Wi-Fi to cellular) is
/// covered by what is already downloaded instead of becoming a gap. Must run
/// before the first song opens; later calls are ignored.
/// Plain words for a pairing-page sign-in that didn't work.
fn phone_sign_in_error(raw: &str) -> String {
    let raw = raw.to_lowercase();
    if raw.contains("access_denied") || raw.contains("denied") {
        "The sign-in was turned down on Spotify's page.".into()
    } else if raw.contains("expired") {
        "The code ran out. Tap Sign in with Spotify for a new one.".into()
    } else {
        "Couldn't finish signing in with Spotify. Try again.".into()
    }
}

/// Writes where the engine broke down, for Settings > Developer. The place in
/// the code only: a message could hold something private.
fn note_panics(file: PathBuf) {
    static ONCE: std::sync::Once = std::sync::Once::new();
    ONCE.call_once(|| {
        let before = std::panic::take_hook();
        std::panic::set_hook(Box::new(move |info| {
            if let Some(at) = info.location() {
                let name = at.file().rsplit(['/', '\\']).next().unwrap_or_default();
                let _ = std::fs::write(&file, format!("{name}:{}", at.line()));
            }
            before(info);
        }));
    });
}

fn fetch_ahead() {
    let params = librespot_audio::AudioFetchParams {
        read_ahead_during_playback: std::time::Duration::from_secs(30),
        maximum_assumed_ping_time: std::time::Duration::from_millis(3000),
        prefetch_threshold_factor: 8.0,
        ..librespot_audio::AudioFetchParams::default()
    };
    let _ = librespot_audio::AudioFetchParams::set(params);
}
