//! Spotifast's engine, as the iPhone app sees it.
//!
//! Phase 1 only proves the engine builds for iOS, links into the app and can
//! reach Spotify over TLS from the phone.

use std::time::Duration;

pub mod audio;
pub mod engine;

uniffi::setup_scaffolding!();

/// One line naming what was built, from the engine itself.
#[uniffi::export]
pub fn core_info() -> String {
    let session = librespot_core::SessionConfig::default();
    let player = librespot_playback::config::PlayerConfig::default();
    format!(
        "Spotifast core {} · librespot {} ({}) · {} · {:?}",
        env!("CARGO_PKG_VERSION"),
        librespot_core::version::SEMVER,
        librespot_core::version::SHA_SHORT,
        if session.client_id.starts_with("58bd") { "iPhone identity" } else { "desktop identity" },
        player.bitrate,
    )
}

/// Asks Spotify for its access points: proves the phone reaches Spotify and
/// trusts its certificate.
#[uniffi::export(async_runtime = "tokio")]
pub async fn reach_spotify() -> String {
    let client = match reqwest::Client::builder().timeout(Duration::from_secs(10)).build() {
        Ok(client) => client,
        Err(e) => return format!("Couldn't start: {e}"),
    };
    let reply = client
        .get("https://apresolve.spotify.com/?type=accesspoint")
        .send()
        .await;
    match reply {
        Ok(reply) => {
            let status = reply.status();
            let points = reply
                .json::<serde_json::Value>()
                .await
                .ok()
                .and_then(|v| v["accesspoint"].as_array().map(Vec::len))
                .unwrap_or(0);
            format!("Reached Spotify: HTTP {}, {points} access points", status.as_u16())
        }
        Err(e) => format!("Couldn't reach Spotify: {e}"),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn names_the_build() {
        let info = super::core_info();
        assert!(info.starts_with("Spotifast core"));
        assert!(info.contains("librespot 0.8"));
    }
}
