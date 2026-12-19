# Spotifast for iPhone

Native player for the Spotifast PC remote, replacing VLC. Plan: `contrib/remote/IOS_APP_PLAN.md` in the Spotifast repo.

**Phase 1 (this build):** app skeleton plus one Siri command, "Hey Siri, Spotifast hello" (Spotifast is a second name Siri can't mix up with Spotify), to check Siri runs it hands-free while driving.

## Get the app
1. On GitHub: **Actions > Build >** the newest green run > **Spotifast-ipa** (downloads a zip). Unzip it to get `Spotifast.ipa`.
2. Plug in the iPhone, open **Sideloadly**, drag `Spotifast.ipa` in, enter your Apple ID, click **Start**.
3. First time only, on the iPhone: **Settings > General > VPN & Device Management >** your Apple ID **> Trust**, then **Settings > Privacy & Security > Developer Mode** on (restarts the phone).

With a free Apple ID the app stops opening after 7 days. Install it again with Sideloadly to reset.

## How it builds
`project.yml` is turned into the Xcode project by XcodeGen on a GitHub Mac runner. The `.ipa` is unsigned; Sideloadly signs it when it installs.
