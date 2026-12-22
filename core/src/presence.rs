//! Spotifast in Spotify's device list ("Spotify Connect").
//!
//! The music the owner hears comes from the app's own player, so speed,
//! reverb and EQ work. Spotify's other apps can't see that player, so a
//! second, silent one ("shadow") runs on a session of its own and is shown
//! as "Spotifast". It follows the real one (same song, same spot, playing or
//! paused), so the PC can take the song over at the right place; and when
//! the PC sends a song to "Spotifast", the shadow gets it and the app plays
//! it for real. Kept apart from the real player on purpose: if this part
//! fails, the music doesn't.

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use librespot_connect::{ConnectConfig, LoadRequest, LoadRequestOptions, PlayingTrack, Spirc};
use librespot_core::authentication::Credentials;
use librespot_core::config::DeviceType;
use librespot_core::{Session, SessionConfig};
use librespot_playback::audio_backend::{Sink, SinkResult};
use librespot_playback::config::{Bitrate, PlayerConfig};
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
    /// It was taken elsewhere or paused from there.
    Pause { uri: String, position_ms: u32 },
}

/// Throws the sound away at the speed it would play, so the shadow's
/// position moves like the real one's.
struct PacedSilence;

impl Sink for PacedSilence {
    fn write(&mut self, packet: AudioPacket, _converter: &mut Converter) -> SinkResult<()> {
        if let AudioPacket::Samples(samples) = packet {
            let frames = samples.len() / CHANNELS;
            std::thread::sleep(Duration::from_secs_f64(frames as f64 / f64::from(RATE)));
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

pub struct Presence {
    spirc: Spirc,
    session: Session,
    shadow: Arc<Player>,
    ours: Arc<Mutex<Ours>>,
    current: Mutex<String>,
}

impl Presence {
    /// Starts the device. `report` hears what the PC does.
    pub async fn start(
        client_id: String,
        credentials: Credentials,
        report: impl Fn(Remote) + Send + Sync + 'static,
    ) -> Result<Presence, String> {
        let session = Session::new(SessionConfig { client_id, ..SessionConfig::default() }, None);
        let shadow = Player::new(
            PlayerConfig { bitrate: Bitrate::Bitrate96, gapless: true, ..PlayerConfig::default() },
            session.clone(),
            Box::new(NoOpVolume),
            || Box::new(PacedSilence),
        );
        let mixer: Arc<dyn Mixer> = Arc::new(SoftMixer::open(MixerConfig::default()).map_err(|e| e.to_string())?);
        let config = ConnectConfig {
            name: "Spotifast".to_owned(),
            device_type: DeviceType::Smartphone,
            ..ConnectConfig::default()
        };
        let (spirc, run) = Spirc::new(config, session.clone(), credentials, Arc::clone(&shadow), mixer)
            .await
            .map_err(|e| e.to_string())?;
        tokio::spawn(run);

        let ours = Arc::new(Mutex::new(Ours::default()));
        let mut events = shadow.get_player_event_channel();
        let watch = Arc::clone(&ours);
        tokio::spawn(async move {
            while let Some(event) = events.recv().await {
                let remote = match event {
                    PlayerEvent::Playing { track_id, position_ms, .. } => Remote::Play { uri: track_id.to_uri(), position_ms },
                    PlayerEvent::Paused { track_id, position_ms, .. } => Remote::Pause { uri: track_id.to_uri(), position_ms },
                    _ => continue,
                };
                let uri = match &remote {
                    Remote::Play { uri, .. } | Remote::Pause { uri, .. } => uri.clone(),
                };
                let echo = watch.lock().map(|o| o.is_echo(&uri, Instant::now())).unwrap_or(true);
                if !echo {
                    report(remote);
                }
            }
        });
        Ok(Presence { spirc, session, shadow, ours, current: Mutex::new(String::new()) })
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
        let same = self.current.lock().map(|c| *c == uri).unwrap_or(false);
        if same {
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
        let request = match context {
            Some(context) => LoadRequest::from_context_uri(context, options),
            None => LoadRequest::from_tracks(vec![uri.to_owned()], options),
        };
        let _ = self.spirc.activate();
        let _ = self.spirc.load(request);
    }

    pub fn pause(&self, uri: &str) {
        self.note(uri);
        let _ = self.spirc.pause();
    }

    pub fn resume(&self, uri: &str) {
        self.note(uri);
        let _ = self.spirc.play();
    }

    pub fn seek(&self, uri: &str, position_ms: u32) {
        self.note(uri);
        let _ = self.spirc.set_position_ms(position_ms);
    }

    /// A song sent here from the PC is now playing for real: remember it, so
    /// following it doesn't load it again.
    pub fn adopt(&self, uri: &str) {
        self.note(uri);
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
