# Handoff: Spotifast for iPhone (state on 19 Dec 2026)

Read this first, then `docs/IOS_APP_PLAN.md` (a copy of the plan; the live
copy is `the Spotifast PC folder\contrib\remote\IOS_APP_PLAN.md`,
so update both when the plan changes).

## Who and what

- the owner is a beginner who uses Windows only. Keep steps short.
- He is porting his Spotifast PC music app (Rust, librespot, egui) to the
  iPhone: a SwiftUI front end over a Rust core (`core/`), bridged with
  UniFFI 0.29. No PC is needed once the app has signed in.
- Builds run on GitHub Actions macOS runners. He installs the `.ipa` with
  Sideloadly using a free Apple ID, so he has to reinstall every 7 days.
- The repo is private: bip0larbear/spotifast-ios, branch `main`. Pushing to
  `main` is approved for this project. Push only working changes, in
  batches.
- The Spotifast PC app lives at `the Spotifast PC folder`
  (not a git repo). Its source in `src/` is where to look for the library,
  search, lyrics (`lyrics.rs`) and speed logic, and for UX ideas.

## Where each phase stands

| Phase | State |
| --- | --- |
| 0 Siri test | Built. Siri heard "Spotifast hello" as Spotify. Second name **"Spotifast"** is committed but not pushed; it goes out with the next build. Not yet confirmed in the car. |
| 1 Rust engine on iPhone | Passed |
| 2 Sign in from the PC, play a song locked | **Passed on the phone**: signs in, plays, lock screen shows title, artist, cover and time, dragging the bar seeks. The sign-in is kept in the Keychain. The app icon is there. |
| 3 Car basics (queue, next/previous, cache, preloading, reconnects, exact resume) | Queue, next/previous and preload built with phase 5; reconnects and exact resume not yet |
| 4 Siri commands (speed, play, pause, skip) | Not started |
| 5 UI mockup, then Home / Library / Search / Queue / Now Playing with lyrics, playlist editing, smart shuffle | **Built, compiles; needs a phone test** (see "State after the phase 5 build") |
| 6 Speed panel (slider, presets, reverb, per-song memory), Spotify Connect, polish | Not started |
| 7 Offline favorites etc. | Later |

## Next steps (the owner, 19 Dec: "make it app like… it feels like an OG iOS prototype")

1. **Mockup first.** Show the owner the design and get his OK before building
   screens. Base it on his quiz answers below: Apple Music style, theme
   tinted by album art, Home / Search / Library tabs, a mini player bar
   above the tabs, Now Playing with the cover plus lyrics, and a speed panel
   with presets and a reverb toggle.
2. Build the real UI together with the phase 3 queue, so Next/Previous work:
   - library: Liked Songs at the top, sorted by recently played
   - search, with tabs for songs, albums, artists and playlists
   - the queue: a simple drag list, smart shuffle
   - Now Playing with synced lyrics
3. Then Siri commands, speed, Spotify Connect and the rest of the plan.
4. Each step ends with a green build and short install steps for the owner.

## State after the phase 5 build (19 Dec, evening)

Built and compiled green in CI (not yet tried on the phone):
- Home / Search / Library, mini player, Now Playing (swipe cover to skip,
  scrubber, shuffle that spreads artists, repeat), queue (drag, delete),
  synced lyrics from LRCLIB, speed sheet (slider, presets, saved presets,
  reverb; pitch moves with speed; per-song memory; last speed for others).
- Theme system: `Sources/Theme.swift`; only Spotify-style exists. Next:
  Spotifast desktop-style, SoundCloud, iTunes (with Day/Night), then the
  rest of `docs/mockup-themes*.html`.
- Library data is the **Web API with its own sign-in** (Settings > Library):
  PKCE with the owner's own Spotify app, redirect `spotifast://auth`
  (`SpotifyAuth.swift`, `SpotifyAPI.swift`). Reason: the keymaster token
  from the librespot session now answers 403 for every scope, and the
  login5 token gets 429 on api.spotify.com (tested 19 Dec). the owner must add
  `spotifast://auth` to the redirect URIs of his Spotify app and paste its
  client ID once. The app owner needs Premium (Spotify's 2026 rules).
- API shapes follow the 2026 changelog (`/playlists/{id}/items`, `item`,
  search limit 10, no artist top-tracks); not yet tried with a real login.
- Not done yet: speed sync with the PC/SpotiPad, Siri speed/play/pause/skip,
  Spotify Connect, playlist editing, offline favorites, CarPlay.
- `phase5-ui` branch = same code as `main`.

## New asks (19 Dec, after the mockup)

- Speed sync with the PC Spotifast and SpotiPad: designed in `docs/IOS_APP_PLAN.md`, "Speed sync". PC is the hub; phone polls `/api/speed/get` and pushes `/api/speed/set`. Built in phase 6.
- Switchable themes (Spotify-style stays one): "Themes" in the plan; mockup in `docs/mockup-themes.html`, waiting for the owner's OK. Build the theme system in phase 5.
- Approved so far: `docs/mockup.html` (Spotify-style) and `docs/mockup-themes.html` (SoundCloud, iTunes, Media Player styles; Spotifast desktop-style added later).
- the owner's extra theme picks (iPod, photocopy, red-and-black, Pixel RPG, Lab readout) are in `docs/mockup-themes-2.html`, waiting for his OK. No automatic theme switching and the phone does not follow the PC theme. "COZY" = cozy pastel (mocked up). Light themes get Day / Night versions.

## the owner's quiz answers (design)

| Area | Choice |
| --- | --- |
| Style | Like Apple Music. Theme tinted by album art |
| Tabs | Home / Search / Library. Home shows his playlists. Mini player bar above the tabs |
| Now Playing | Cover plus lyrics. Swipe the cover to skip. Haptics off |
| Icon | The Spotifast logo (done) |
| Speed | Slider and presets, plus custom presets he saves. Pitch moves with speed (nightcore / slowed) |
| Reverb | A toggle inside the speed slider (slowed + reverb). A built-in "Slowed + reverb" preset: 0.85x with reverb on |
| Speed memory | Per song, never resets: a song he set keeps its speed; any other song plays at the last speed used |
| Siri | Speed plus play, pause and skip. Phrases start with the app name (now also "Spotifast") |
| CarPlay | The Now Playing screen |
| After a call or Siri | Resume at the exact spot |
| Preloading | As much as it can (2 GB disk cache) |
| Quality | Highest (320 kbps) on cellular and Wi-Fi |
| Library | Sorted by recently played. Liked Songs at the top |
| Search | Tabs for songs, albums, artists and playlists |
| Queue | A simple list he drags to reorder |
| Shuffle | Smarter: spreads out songs by the same artist |
| Lyrics | From day one: Spotify's synced lyrics, then LRCLIB |
| Playlists | Add and remove songs |
| Spotify Connect | Yes |
| Sign-in | Pairing from the PC (done) |
| Offline | Spotifast saves favorites later. Tell him when it's safe to delete the Spotify app's cache: only after offline favorites are verified in airplane mode |

## Decisions made while he was away (all recorded in the plan)

- Siri second name: "Spotifast", replacing
  "Speedy". The app also tells Siri the name is said "Spoti Fast"
  (`CFBundleSpokenName` and `INAlternativeAppNames` in `project.yml`).
- The phone signs in as Spotify's desktop client and says it is a Mac.
- The sign-in is kept in librespot's cache plus the Keychain.
- Song cache: 2 GB, in Application Support/Spotifast, kept out of iCloud backups.
- The lock screen until the queue exists: Back restarts the song; Next is
  disabled.
- The app icon: the Spotifast logo (green play button) on a dark background,
  in `Sources/Assets.xcassets`.

## What was fixed on 19 Dec (don't undo these)

1. **Crash on Sign in:** `Session::new` ran outside the tokio runtime.
   `Engine::start` now begins with `self.runtime.enter()`. The release
   profile uses `panic = "unwind"`, so a Rust panic becomes a Swift error
   instead of an abort.
2. **Hang on "Signing in…":** rustls native roots find no certificates on
   iOS. librespot panicked inside a spawned task and tokio dropped the panic
   silently. Now:
   - the build uses **webpki roots** (reqwest and librespot features)
   - the connect runs in its own task, so a panic shows up as an error
   - a 30-second timeout ends a stalled sign-in with a message
3. **"Try another access point":** Spotify rejects the iPhone platform for
   the desktop sign-in handed over from the PC. librespot is **vendored** in
   `core/vendor/librespot` (the crmne fork at 8ba22cd) with one change:
   `core/src/config.rs` sets `OS = "macos"` when the target is iOS. The
   `[patch.crates-io]` entries in `core/Cargo.toml` point there.
4. **The sign-in didn't survive a reinstall:** `Engine::saved_sign_in()`
   gives the app the JSON, and `Sources/Keychain.swift` keeps it. At launch
   the app uses the cache, or the Keychain if the cache is gone.
5. **The lock screen showed the raw URI:** the engine now sends `Track`
   (title, artist, album, duration, cover URL) from librespot's
   `TrackChanged`, plus `Position` on seek. `AppModel.updateLockScreen` fills
   in Now Playing, including the artwork.
6. **The app icon:** a 1024 px opaque PNG in `Sources/Assets.xcassets`.
7. **Signing in a second time in one run:** `RingSink` takes the sound ring
   again if the old player let go of it late.

## How the build works

- `.github/workflows/build.yml` runs on macos-15:
  1. rust-toolchain 1.98.0, aarch64-apple-ios
  2. cargo build of the staticlib
  3. uniffi-bindgen (`core/bindgen`, library mode on the `.a`)
  4. an xcframework with `core/include/module.modulemap`
  5. XcodeGen (`project.yml`)
  6. an unsigned archive, zipped as the `Spotifast-ipa` artifact
- It runs only when `core/**`, `Sources/**`, `project.yml` or the workflow
  change. Docs don't trigger a build.
- **Budget:** a free account gets about 200 macOS minutes a month, because
  macOS minutes count 10x against 2,000. A build takes about 2 minutes, so
  about 90 builds a month at most. About 14 were used by 19 Dec. So:
  - test locally first: `cd core; cargo test --lib`
  - check the generated Swift names before writing Swift: run
    `cargo build --lib`, then from `core/bindgen` run
    `cargo run -- generate --library ../target/debug/spotifast_core.lib --language swift --out-dir <tmp>`
  - batch several fixes into one push
- Swift can't be compiled on Windows. Write it carefully; CI is the first
  compile.
- On Windows, `cargo check --target aarch64-apple-ios` fails at ring's C
  build. That's expected: only CI can build for iOS.

## Pairing and real-account testing

- The Spotifast page (the phone remote, served over Tailscale on port
  47850) has a **"Set up iPhone app"** button. It opens a 2-minute,
  one-time window and copies `http://<pc>:47850/api/pair?key=…`. The app
  fetches that link, and the PC answers with
  `{"credentials": …}` (the Playback grant).
- The PC side is in `src/remote.rs` (`pairing()`, `/api/pair/open`,
  `/api/pair`) in the Spotifast PC repo.
- To test against the real account on the PC (loopback only):
  1. POST `http://127.0.0.1:47850/api/pair/open?key=<key>`.
  2. GET `/api/pair?key=<key>` into a file in the scratchpad.
  3. Run `SPOTIFAST_PAIR_FILE=<file> cargo test --lib real_sign_in -- --ignored --nocapture`.
     It signs in, plays a track, checks the saved sign-in and signs in again
     from it.
  4. Delete the file afterwards.
  - The key is in the user env var `SPOTIFAST_REMOTE_KEY`.
  - **Never log or print the key or the credentials**, and never send them
    anywhere else.
- Don't restart the owner's Spotifast PC app without asking. He restarts it with
  the page's Restart button.

## Working with the owner

- Send design and app questions as notifications. If he doesn't answer in
  about 5 minutes, pick what fits his quiz and the plan, add it to the
  plan's "Decisions made while you were away", and stop only for things
  only he can do.
- After each build, give him short steps:
  1. Actions → newest green run → download Spotifast-ipa → unzip.
  2. Sideloadly → Start.
  3. What to try, and what to report.

## Status at 2026-12-20 ~21:20 UTC (written when the owner stopped the build work)

the owner: "don't even have it build without it checked by the fresh start by Opus."
A fresh Opus session takes over and should check everything below before
building or pushing anything further. Nothing else was pushed after this note.

### State of branches
- `main` (a78c07c, pushed, CI green): Siri song intents, reverb makeup gain (+12%
  ramped), "Save speed for this song", and the **reliability batch**: playlists
  and Liked Songs load page by page (`SpotifyAPI.trackPages`, first page at once,
  rest in parallel batches), cached on disk (`TrackCache`), tapping play queues
  the whole playlist even while loading (`AppModel.appendLoaded`/`expectsMore`),
  audio engine restarts after route/config changes (`AudioOut.watchEngine`),
  interruption handling (ignores "was suspended", resumes if the break was
  under 90 s), a disconnect re-plays the current song at its position.
  **None of this has been tried on a phone or reviewed.** Treat it as unchecked.
- `carplay` (3863e8b, pushed, CI green, **WIP, unchecked, not merged**):
  - hold Next/Previous (seekForward/Backward commands) steps speed ±0.05 every 0.25 s;
  - CarPlay/lock-screen playback-rate, shuffle, repeat and like commands;
  - album title shows "· reverb" when reverb is on;
  - `.github/workflows/build.yml` step that renames the app from the repo variable
    `APP_NAME` (set on GitHub to "Spotifast", private to this private repo;
    unset in any public copy it stays Spotifast).
  Not verified on a phone. Whether CarPlay actually shows each button, versus
  only the lock screen, is unknown.
- Uncommitted work: none (other than untracked `.impeccable/` dirs, intentionally not committed).

### Known bugs (from the owner, not yet fixed or fixed-but-unverified)
1. Uncached playlists ("all", "small") load very slowly. (Paged loading + cache is on `main`, unverified.)
2. Playing an uncached playlist refused to play the whole playlist; he was stuck on Liked Songs. (Queue-while-loading is on `main`, unverified.)
3. Music stops on its own during normal use. (Engine restart + interruption changes on `main`, unverified; other suspects: `finishWhenHeard` end-of-track logic, session `Disconnected` watcher, background suspension, network switches.)
4. **Queue swipe**: fully swiping a row shows "Added to queue" but the song is not queued. Not looked at yet. The toast must only show after the add really happens. See `TrackRow` in `Components.swift` and `AppModel.addToQueue`; possibly the empty-queue case or the `swipeUntil` guard.
5. The "Spotify isn't installed" message. Not from the app: no such string in the code. It is Siri saying it when a phrase is heard as "Spotify" (Siri keeps hearing "Spotifast" as Spotify). The Spotifast name (on `carplay`) is the intended fix. Ask the owner where he sees it if it persists.
6. Siri: unrecognised phrases open the app and leave the "Running your Shortcut" banner up; not diagnosed. The speed intent asks for a number.

### Queued requests, in priority order
1. Reliability pass (items above) plus a stability pass on start, skip, queue, background and network switches. Tell the owner what was broken and fixed.
2. Three-subagent review (the owner said yes, after the fixes): a gym user on one big playlist, a heavy Spotify user living in library/queue, and a casual listener each walk the code screen by screen against Spotify, list what is missing or broken. Report the combined list to the owner **before** building from it. They read code only; they cannot run the app.
3. Private name (done on `carplay` via `APP_NAME`; needs checking and merge). The private name stays out of anything public.
4. CarPlay: hold Next/Previous changes speed, plus fuller Now Playing controls (speed, reverb, presets, like, shuffle, repeat). Built on `carplay`; unverified. Tell the owner which controls CarPlay really shows versus only the lock screen.
5. Siri song requests: "Put X next on Spotifast/Spotifast", "Queue X", "Play X" are on `main`. Speed and reverb options only work in a Shortcut.
6. Later: themes with special layouts, artist top songs, stats, device control, offline favourites, PC speed sync (only if the owner says).

### Rules still in force
Push only CI-green, checked batches. Never log the pairing key. Don't restart the PC app without asking. Don't message other sessions.
