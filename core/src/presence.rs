//! Spotifast in Spotify's device list ("Spotify Connect").
//!
//! The music the owner hears comes from the app's own player, so speed,
//! reverb and EQ work. Spotify's other apps can't see that player, so a
//! second, silent one ("shadow") runs on a session of its own and is shown
//! as "Spotifast". It follows the real one (same song, same spot, playing or
//! paused), so the PC can take the song over at the right place; and when
//! the PC sends a song to "Spotifast", the shadow gets it and the app plays
//! it for real. It downloads no songs (`PlayerConfig::silent`): a second copy
//! of each cost data and a second key, which made the real one start later.
//! Kept apart from the real player on purpose: if this part
//! fails, the music doesn't.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use librespot_connect::{asked_by_others, ConnectConfig, LoadRequest, LoadRequestOptions, PlayingTrack, Spirc};
use librespot_core::authentication::Credentials;
use librespot_core::config::DeviceType;
use librespot_core::{Session, SessionConfig};
use librespot_playback::audio_backend::{Sink, SinkResult};
use librespot_playback::config::PlayerConfig;
use librespot_playback::convert::Converter;
use librespot_playback::decoder::AudioPacket;
use librespot_playback::mixer::softmixer::SoftMixer;
use librespot_playback::mixer::{Mixer, MixerConfig, NoOpVolume};
use librespot_playback::player::{Player, PlayerEvent};

use crate::audio::{CHANNELS, RATE};

/// A command of ours counts as ours for this long, so the shadow's answer to
/// it isn't taken for the PC doing something.
const OURS_FOR: Duration = Duration::from_secs(4);

/// What the PC (or another Spotify app) did with "Spotifast".
#[derive(Debug, Clone, PartialEq)]
pub enum Remote {
    /// A song was sent here: play it for real from this spot.
    Play { uri: String, position_ms: u32 },
    /// Paused from another device.
    Pause { uri: String, position_ms: u32 },
    /// What another device is playing, live: shown in Spotifast while
    /// Spotifast itself isn't playing. `device` empty means nothing plays.
    Elsewhere(ElsewhereState),
}

/// Another device's playback, as Spotify tells every device.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct ElsewhereState {
    pub device: String,
    pub uri: String,
    pub context_uri: String,
    pub position_ms: u32,
    pub duration_ms: u32,
    pub playing: bool,
    pub shuffle: bool,
    pub repeat: bool,
}

/// The speed the music plays at, times 1000, so the silent copy keeps pace.
static SPEED: AtomicU32 = AtomicU32::new(1000);

/// Where a device's song is now: Spotify gives the position at a moment;
/// while it plays, add the time since (at its speed).
pub fn position_now(as_of_ms: i64, timestamp_ms: i64, now_ms: i64, playing: bool, speed: f64) -> u32 {
    let gone = if playing { ((now_ms - timestamp_ms).max(0) as f64 * if speed > 0.0 { speed } else { 1.0 }) as i64 } else { 0 };
    (as_of_ms + gone).clamp(0, u32::MAX as i64) as u32
}

/// Throws the sound away at the speed it would play, so the shadow's
/// position moves like the real one's.
struct PacedSilence;

impl Sink for PacedSilence {
    fn write(&mut self, packet: AudioPacket, _converter: &mut Converter) -> SinkResult<()> {
        if let AudioPacket::Samples(samples) = packet {
            let frames = samples.len() / CHANNELS;
            let speed = f64::from(SPEED.load(Ordering::Relaxed).max(250)) / 1000.0;
            std::thread::sleep(Duration::from_secs_f64(frames as f64 / f64::from(RATE) / speed));
        }
        Ok(())
    }
}

/// The last thing we told the shadow to do, to tell our echoes from the PC.
#[derive(Default)]
pub struct Ours {
    uri: String,
    at: Option<Instant>,
}

impl Ours {
    pub fn note(&mut self, uri: &str) {
        self.uri = uri.to_owned();
        self.at = Some(Instant::now());
    }

    /// Whether an event about `uri` is the shadow answering us.
    pub fn is_echo(&self, uri: &str, now: Instant) -> bool {
        self.at.is_some_and(|at| now.duration_since(at) < OURS_FOR) && (self.uri == uri || self.uri.is_empty())
    }
}

/// Tells the PC's doing from the shadow's own: the shadow moves on by itself
/// when a song ends (in its own order, which isn't Spotifast's), skips one it
/// can't get, or starts another when a playlist won't open. Taken for the PC,
/// that threw away the playlist being played.
#[derive(Default)]
pub struct Asked {
    /// Requests already accounted for.
    seen: u64,
}

impl Asked {
    /// The shadow moved on by itself: whatever was asked before is over.
    pub fn settle(&mut self, asked: u64) {
        self.seen = asked;
    }

    /// Whether what the shadow just did is something another device asked for.
    pub fn is_theirs(&mut self, asked: u64) -> bool {
        let theirs = asked > self.seen;
        self.seen = asked;
        theirs
    }
}

pub struct Presence {
    spirc: Spirc,
    session: Session,
    shadow: Arc<Player>,
    ours: Arc<Mutex<Ours>>,
    current: Arc<Mutex<String>>,
    /// Whether "Spotifast" is the device playing in Spotify's eyes. While it
    /// isn't, Spotify ignores play, pause and seeks: the next follow makes it
    /// the device again and loads the song afresh.
    active: Arc<AtomicBool>,
    /// The shadow is on another song than the real player: load it again.
    strayed: Arc<AtomicBool>,
}

impl Presence {
    /// Starts the device. `report` hears what the PC does.
    pub async fn start(
        client_id: String,
        credentials: Credentials,
        name: String,
        tablet: bool,
        report: impl Fn(Remote) + Send + Sync + 'static,
    ) -> Result<Presence, String> {
        let session = Session::new(SessionConfig { client_id, ..SessionConfig::default() }, None);
        let shadow = Player::new(
            PlayerConfig { silent: true, gapless: true, ..PlayerConfig::default() },
            session.clone(),
            Box::new(NoOpVolume),
            || Box::new(PacedSilence),
        );
        let mixer: Arc<dyn Mixer> = Arc::new(SoftMixer::open(MixerConfig::default()).map_err(|e| e.to_string())?);
        let config = ConnectConfig {
            name,
            device_type: if tablet { DeviceType::Tablet } else { DeviceType::Smartphone },
            ..ConnectConfig::default()
        };
        let (spirc, run) = Spirc::new(config, session.clone(), credentials, Arc::clone(&shadow), mixer)
            .await
            .map_err(|e| e.to_string())?;
        tokio::spawn(run);

        let ours = Arc::new(Mutex::new(Ours::default()));
        let active = Arc::new(AtomicBool::new(false));
        let report = Arc::new(report);

        // Which device plays, and what: Spotify tells every device. When it's
        // another one, Spotifast shows it; when Spotifast stops being the one,
        // the real player pauses (the PC took the song).
        let me = session.device_id().to_owned();
        let mut cluster = spirc.watch_cluster_state();
        let mut player_state = spirc.watch_player_state();
        let (watch_active, tell) = (Arc::clone(&active), Arc::clone(&report));
        let current = Arc::new(Mutex::new(String::new()));
        let current_uri = Arc::clone(&current);
        tokio::spawn(async move {
            loop {
                tokio::select! {
                    changed = cluster.changed() => if changed.is_err() { break },
                    changed = player_state.changed() => if changed.is_err() { break },
                }
                let (active_id, device) = {
                    let c = cluster.borrow();
                    let id = c.active_device_id.clone().unwrap_or_default();
                    let name = c.devices.get(&id).map(|d| d.device_alias.clone()).unwrap_or_default();
                    (id, name)
                };
                let was_me = watch_active.load(Ordering::SeqCst);
                if active_id == me {
                    watch_active.store(true, Ordering::SeqCst);
                    continue;
                }
                watch_active.store(false, Ordering::SeqCst);
                let state = player_state.borrow().clone();
                let elsewhere = match (active_id.is_empty(), state) {
                    (false, Some(s)) => {
                        let now = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_millis() as i64).unwrap_or(0);
                        let playing = s.is_playing && !s.is_paused;
                        ElsewhereState {
                            device,
                            uri: s.track.as_ref().map(|t| t.uri.clone()).unwrap_or_default(),
                            context_uri: s.context_uri.clone(),
                            position_ms: position_now(s.position_as_of_timestamp, s.timestamp, now, playing, s.playback_speed),
                            duration_ms: s.duration.clamp(0, u32::MAX as i64) as u32,
                            playing,
                            shuffle: s.options.shuffling_context,
                            repeat: s.options.repeating_context || s.options.repeating_track,
                        }
                    }
                    _ => ElsewhereState::default(),
                };
                // The PC took the song from Spotifast: pause here.
                if was_me && !elsewhere.device.is_empty() {
                    let uri = current_uri.lock().map(|u| u.clone()).unwrap_or_default();
                    tell(Remote::Pause { uri, position_ms: 0 });
                }
                tell(Remote::Elsewhere(elsewhere));
            }
        });
        let mut events = shadow.get_player_event_channel();
        let watch = Arc::clone(&ours);
        let events_report = Arc::clone(&report);
        let strayed = Arc::new(AtomicBool::new(false));
        let (stray, real) = (Arc::clone(&strayed), Arc::clone(&current));
        let mut asked = Asked::default();
        asked.settle(asked_by_others());
        tokio::spawn(async move {
            while let Some(event) = events.recv().await {
                let remote = match event {
                    PlayerEvent::Playing { track_id, position_ms, .. } => Remote::Play { uri: track_id.to_uri(), position_ms },
                    PlayerEvent::Paused { track_id, position_ms, .. } => Remote::Pause { uri: track_id.to_uri(), position_ms },
                    PlayerEvent::EndOfTrack { .. } | PlayerEvent::Unavailable { .. } => {
                        asked.settle(asked_by_others());
                        continue;
                    }
                    _ => continue,
                };
                let uri = match &remote {
                    Remote::Play { uri, .. } | Remote::Pause { uri, .. } => uri.clone(),
                    Remote::Elsewhere(_) => continue,
                };
                let echo = watch.lock().map(|o| o.is_echo(&uri, Instant::now())).unwrap_or(true);
                if echo {
                    continue;
                }
                if asked.is_theirs(asked_by_others()) {
                    events_report(remote);
                } else if real.lock().map(|r| *r != uri).unwrap_or(false) {
                    stray.store(true, Ordering::SeqCst);
                }
            }
        });
        Ok(Presence { spirc, session, shadow, ours, current, active, strayed })
    }

    fn note(&self, uri: &str) {
        if let Ok(mut ours) = self.ours.lock() {
            ours.note(uri);
        }
    }

    /// The real player started a song: the shadow follows, in its playlist
    /// or album when there is one so the PC can carry on from there.
    pub fn follow(&self, uri: &str, context: Option<String>, position_ms: u32, playing: bool) {
        self.note(uri);
        let active = self.active.load(Ordering::SeqCst);
        let strayed = self.strayed.swap(false, Ordering::SeqCst);
        let known = active && self.current.lock().map(|c| *c == uri).unwrap_or(false);
        if known && !strayed {
            let _ = self.spirc.set_position_ms(position_ms);
            let _ = if playing { self.spirc.play() } else { self.spirc.pause() };
            return;
        }
        if let Ok(mut c) = self.current.lock() {
            *c = uri.to_owned();
        }
        let options = LoadRequestOptions {
            start_playing: playing,
            seek_to: position_ms,
            context_options: None,
            playing_track: Some(PlayingTrack::Uri(uri.to_owned())),
        };
        // It left this very song: its playlist led it elsewhere, so the song alone.
        let context = if known { None } else { context };
        let request = match context {
            Some(context) => LoadRequest::from_context_uri(context, options),
            None => LoadRequest::from_tracks(vec![uri.to_owned()], options),
        };
        let _ = self.spirc.activate();
        let _ = self.spirc.load(request);
        // Spotify confirms in a moment; until then, don't load it again.
        self.active.store(true, Ordering::SeqCst);
    }

    pub fn pause(&self, uri: &str) {
        self.note(uri);
        let _ = self.spirc.pause();
    }

    pub fn resume(&self, uri: &str) {
        self.note(uri);
        let _ = self.spirc.play();
    }

    /// Shuffle and repeat as Spotifast has them, for the PC to show.
    pub fn modes(&self, shuffle: bool, repeat_all: bool, repeat_one: bool) {
        let _ = self.spirc.shuffle(shuffle);
        let _ = self.spirc.repeat(repeat_all);
        let _ = self.spirc.repeat_track(repeat_one);
    }

    /// The phone's volume (0–1), for the PC's volume slider.
    pub fn volume(&self, level: f32) {
        let _ = self.spirc.set_volume((level.clamp(0.0, 1.0) * 65535.0) as u16);
    }

    pub fn set_speed(speed: f32) {
        SPEED.store((speed.clamp(0.25, 4.0) * 1000.0) as u32, Ordering::Relaxed);
    }

    pub fn seek(&self, uri: &str, position_ms: u32) {
        self.note(uri);
        let _ = self.spirc.set_position_ms(position_ms);
    }

    /// A song sent here from the PC is now playing for real: remember it, so
    /// following it doesn't load it again.
    pub fn adopt(&self, uri: &str) {
        self.note(uri);
        self.strayed.store(false, Ordering::SeqCst);
        if let Ok(mut c) = self.current.lock() {
            *c = uri.to_owned();
        }
    }

    pub fn stop(&self) {
        let _ = self.spirc.shutdown();
        self.shadow.stop();
        self.session.shutdown();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn another_devices_position_moves_while_it_plays() {
        assert_eq!(position_now(10_000, 1_000, 4_000, true, 1.0), 13_000);
        assert_eq!(position_now(10_000, 1_000, 4_000, false, 1.0), 10_000, "paused: stays");
        assert_eq!(position_now(10_000, 1_000, 3_000, true, 1.5), 13_000, "at 1.5x it moves faster");
        assert_eq!(position_now(10_000, 5_000, 4_000, true, 1.0), 10_000, "clock skew never goes back");
    }

    #[test]
    fn a_song_that_ends_is_not_the_pc_sending_the_next() {
        let mut asked = Asked::default();
        asked.settle(3);
        assert!(!asked.is_theirs(3), "nobody asked: the shadow moved on by itself");
        assert!(asked.is_theirs(4), "the PC sent a song");
        assert!(!asked.is_theirs(4), "one request, one answer");
        asked.settle(5);
        assert!(!asked.is_theirs(5), "asked before the song ended, then it moved on");
    }

    #[test]
    fn our_own_commands_are_not_taken_for_the_pc() {
        let mut ours = Ours::default();
        let now = Instant::now();
        assert!(!ours.is_echo("spotify:track:a", now), "nothing asked yet: it's the PC");
        ours.note("spotify:track:a");
        assert!(ours.is_echo("spotify:track:a", Instant::now()), "the shadow answering us");
        assert!(!ours.is_echo("spotify:track:b", Instant::now()), "another song is the PC");
        assert!(!ours.is_echo("spotify:track:a", Instant::now() + Duration::from_secs(5)), "long after: the PC");
    }
}
