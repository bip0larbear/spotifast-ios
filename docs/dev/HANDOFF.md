# Handoff: Spotifast for iPhone (state on 20 Dec 2026, evening)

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
- The repo is public: bip0larbear/spotifast-ios, branch `main`. Run
  `bash tools/privacy-check.sh` before every commit. Pushing to
  `main` is approved for this project. Push only working changes, in
  batches.
- The Spotifast PC app lives at `the Spotifast PC folder`
  (not a git repo). Its source in `src/` is where to look for the library,
  search, lyrics (`lyrics.rs`) and speed logic, and for UX ideas.

## Where things stand (20 Dec, night)

| Area | State |
| --- | --- |
| Sign-in (pairing from the PC), playback, lock screen | Works on the phone |
| UI: Home / Search / Library, Now Playing, queue, lyrics, themes, speed sheet, EQ | Built; used on the phone |
| Siri / Shortcuts: play/pause, next, previous, speed, reverb, presets, play/queue a song | Built. Siri hears "Spotifast" as Spotify, so the app is built as **"Spotifast"** and every phrase also starts with the name ("Spotifast next song") |
| CarPlay / lock screen extras: hold Next/Previous changes speed, rate, shuffle, repeat | Built (`setUpExtraRemoteCommands`), not tried in the car. Which buttons CarPlay really shows is unknown |
| Reliability batch (branch `fixes`) | On `main`. the owner tried it: works |
| Review batches 1-3 (branches `review1`, `review2`, `review3`) | On `main`, CI green, **not tried on the phone yet**. List and status in `docs/dev/REVIEW-2026-12-20.md` |
| Speed sync with the PC/SpotiPad, Spotify Connect, offline favorites, more themes | Not started |

### Review batches (20 Dec, night)

the owner said "it's still all simple" and, while away, to keep building. Three
reviewers (gym user, heavy library user, casual listener) read every screen;
the ranked list is `docs/dev/REVIEW-2026-12-20.md`. Built so far:
- **Batch 1 (fixes):** shuffle mixes later pages into the whole queue; a
  cancelled swipe can't block taps; tapping a song keeps shuffle; Previous
  keeps "Queued by you"; queue rows don't swipe; Clear upcoming asks first;
  lock screen shows real shuffle/repeat; whole libraries load (40 pages);
  Add to playlist shows only editable playlists (`ownerId`, `collaborative`,
  `Library.userId`); recent searches only on Search or opening a result;
  `CoverCache` (memory + 150 MB disk, decoded at shown size, fade in);
  colour fades between songs; 44 pt buttons; lyrics no longer flash "No lyrics".
- **Batch 2 (looks):** page header with cover colour, song count and length,
  round play/pause, title into the bar; "…" on song rows with Remove from this
  playlist / Liked Songs; long-press Play / Shuffle play / Share on playlists,
  albums, artists (`ItemActions.swift`); Home greeting + Jump back in (recent
  albums); Library search + Creator sort; playing list in green; Now Playing
  cover follows the finger, pull-down follows the finger, AirPlay button;
  half-height speed sheet with - / +; tap the current tab to start it over.
- **Batch 3:** Siri "Spotifast like this song" (replaced the Hello shortcut;
  Apple allows 10); plain-language network and server errors.

- **Layout (21 Dec):** lists now leave room for the mini player and tab bar
  (the owner couldn't tap the last playlist); found and checked with the Screens
  workflow. Also: chips don't wrap on small iPhones, lists fade behind the
  mini player, buttons use the theme colour, solid queue headers, taller
  speed sheet, single Home title.
- **Hold Next/Previous (car):** one speed preset per hold (with its reverb),
  repeats within 0.8 s ignored; the title shows "· 0.85× + reverb".

- **Repo is public (21 Dec):** so Actions minutes are free. History was
  rewritten first: no owner name, email, private app name or PC paths
  anywhere; commits are by "Spotifast developer". Keep it that way: never
  write the owner's name, the private app name, emails, paths or device
  names into the repo, commit messages or build logs. GitHub builds plain
  "Spotifast"; `tools/get-latest-ipa.ps1` renames the app on the PC from
  `%USERPROFILE%\.spotifast-app-name` (one line, never committed).
- **Build minutes:** before any macOS run on a private repo, check what's
  left and warn first; the Screens run (~8 Mac min) only on request or on
  the `screens` branch. (Ran out on 20 Dec while private: ~195 Mac min.)
- **Merged 21 Dec, all 12 touch tests green on both iPhones:** own presets
  only (all deletable), one Done/Close, fine 0.75–1.5× slider, lyrics header
  closes on tap or pull, output device on mini player and Now Playing, thin
  scrubber, scrolling long titles. Small follow-up: on the iPhone SE the
  device name in the Now Playing row is cut to a few letters.
- **Spotify comparison:** `docs/dev/SPOTIFY-CHECKLIST.md`, every screen element
  marked present/missing/different, with a ranked build order. Next up from
  it: Search browse tiles, About-the-artist/credits on Now Playing, animated
  playing bars, playlist save button and sheet menus, Library pins/grid,
  create/edit playlists, artist Follow and top 5.

Unsure until tried on the phone: the "…" menu inside a tappable row (should
open the menu, not play the song); removing from a playlist (2026 API body
`{"items":[{"uri"}]}`, falls back to `/tracks`); the header colour on light themes.

### The reliability batch (`fixes`, after the review on 20 Dec)

What was wrong, and what changed:
1. **Slow playlists:** pages were fetched one at a time and cut at 500 songs
   (Liked Songs at 200). Now `TrackLoads` (app-wide, not tied to the screen)
   shows the saved copy at once, loads the first page, then 4 pages at a time;
   only a complete list is saved (`TrackCache`). Settings > Developer:
   reliability shows how long the last first page took.
2. **Playlists not playing fully:** the cut-off above; the WIP version also
   stopped loading (and saved a cut-short list) when you left the page; the
   saved queue was a 300-song window. Now loading carries on after you leave,
   later pages join the queue, and the whole queue is saved in
   `Application Support/Spotifast/queue.json` (position saved separately).
3. **Music stopping:** no retry after a failed reconnect (dead zones), no
   reconnect when the network came back, nothing noticed a stalled download,
   and the audio engine stopped on route changes (fixed in the WIP). Now:
   reconnects back off (4 s up to 60 s) and retry at once when the network or
   the app comes back; a watchdog reloads the song where it was if the sound
   stops moving for 8 s while playing, or a song loads for 20 s (after two
   tries it skips). Settings shows how often that happened.
4. **Queue swipe "added" but not queued:** songs went to the end of the whole
   playlist, a new playlist wiped them, and shuffle off dropped them. Now
   there is a "Queued by you" block (`AppModel.userQueued`) right after the
   current song, as in Spotify: it survives starting a playlist and shuffle,
   and the queue screen shows it as its own section.
5. **"Spotify isn't installed":** Siri, not the app (see the Siri row above).
6. **Songs slow to start:** the app now reconnects when it comes to the front
   or the network returns, so a tap doesn't wait for a sign-in, and a tap
   during sign-in plays when it finishes instead of failing. Settings shows
   the last start times; use them to find the next cause.
7. Also: the library's token refresh now happens once at a time (parallel
   page loads could race Spotify's one-use refresh tokens and sign the
   library out); 429s wait and retry; the lock-screen Like command was
   removed because it replaces the Previous button on the iPhone.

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
| Preloading | As much as it can (song cache up to 2 GB by itself, by free space; see Storage) |
| Quality | Highest (320 kbps) on cellular and Wi-Fi unless picked otherwise in Settings (`SoundQuality`) |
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
- Song cache: in Caches/Spotifast/songs, sized by free space (see Storage).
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

## Screenshots of every screen (the "Screens" workflow)

Code reading can't see layout, so `.github/workflows/screens.yml` runs the app
in the iPhone Simulator with made-up data (`-demo`, `Sources/Demo.swift`; no
Spotify, no network) on an iPhone SE and an iPhone 16 Pro Max.
`UITests/ScreensTests.swift` walks Home, Library, a playlist, Search, Now
Playing, the speed sheet, the queue and Settings, top and bottom, and saves a
picture of each, plus `checks.txt` (the last rows must sit above the mini
player). It runs only by hand (`gh workflow run screens.yml --ref <branch>`)
or on a push to the `screens` branch, since Mac minutes count 10x. Download
the `screens` artifact, look at every picture, and have reviewers do the same
before calling a UI change done.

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
- **Every bug he reports is a class, not a one-off.** Before fixing, find
  every similar control, screen and gesture in the app, fix them all, and
  add tests that cover all of them (like `SwipeSafetyTests`, which swipes
  on every button of every screen). Tell him how far the fix reached. He
  counts these as major: they are constant, and fixing one at a time means
  he finds the same bug again on the next button.

## Known bugs and open questions

- Siri: phrases Siri doesn't recognise open the app and leave the "Running
  your Shortcut" banner up; not diagnosed. "Spotifast speed" asks for a
  number (a number can't be part of an App Shortcut phrase; presets can).
- An AVAudioSession media-services reset (rare) needs the whole audio graph
  rebuilt; `AudioOut` only restarts the engine.
- A brief Bluetooth drop in the car counts as "headphones unplugged" and
  pauses, as in Spotify.

## Queued requests, in priority order

0. the owner tries review batches 1-3 (see `docs/dev/REVIEW-2026-12-20.md`), then
   pick from batch 3 of that list: first-launch welcome, playlist create /
   rename / reorder, keep playing when the queue ends, search browse tiles.
1. Done: the owner tried the `fixes` build: long playlists (play, leave the page, check
   the queue), swipe to queue then play another playlist, a drive with dead
   zones, and the numbers in Settings > Developer: reliability.
2. Done (list in `docs/dev/REVIEW-2026-12-20.md`): three-subagent review: a gym user on one
   big playlist, a heavy Spotify user living in library/queue, and a casual
   listener each walk the code screen by screen against Spotify and list what
   is missing or broken. Report the combined list to the owner **before**
   building from it. They read code only.
3. CarPlay: tell the owner which controls CarPlay really shows versus only the
   lock screen.
4. Devices, in this order (owner, 21 Dec): **iPhone > foldable iPhone > iPad**.
   **Tell the owner plainly the moment foldable support is done and
   installable, and again when iPad support is** (owner, 22 Dec): he will make
   thumbnails and a showcase video from them.
   iPhone tests run on every change and never wait for the others. iPad and
   foldable get screens, touch, scroll and turning tests (the `ipad` share);
   layouts must use the space (not a stretched phone), and survive turning,
   Split View, Slide Over and folding mid-song without stopping. No foldable
   simulator exists yet; the test script uses one as soon as Xcode has it.
5. Idea only, after the iPad layouts (owner, 21 Dec): **layer themes.** The
   editor feels too simple. A theme becomes a stack of layers the app already
   knows how to draw, each with its own settings, still plain data with no
   scripting, read by the same safe `ThemeFile` reader (known keys, checked
   ranges, size caps): the disc (size, position, shape, border, spin), an
   aura/glow around it (colour, size, blur, opacity, pulse with the music,
   following playback speed), backgrounds (gradient, blurred cover, grain),
   shapes and effects (rings, waves, particles, shadows), and the place and
   size of each piece. Design it before building; keep old theme files working.
6. Idea only, after layer themes (owner, 21 Dec): **local files.** Import
   MP3, WAV, M4A/AAC, FLAC and AIFF from Files, by sharing to the app, or by
   dragging on iPad (demos, live recordings). Edit the details in the app:
   title, artist, album, and a cover picked from Photos or Files (PNG/JPG),
   which iTunes only allowed on a PC. Local songs get speed, reverb, EQ,
   themes, lyrics-free Now Playing and the queue like Spotify songs, and mix
   into playlists and the queue. Treat every imported file as untrusted, as
   theme files are: size caps, decode with Apple's frameworks only (no
   custom parsers), covers re-encoded and shrunk, metadata text cleaned and
   capped. Playback goes through the same speed/reverb/EQ chain
   (AVAudioFile into the engine, beside the Spotify source). Stored only on
   the phone, never uploaded.
5a. Now, before layer themes (owner, 22 Dec): **themes are recreations,
   not reskins.** Each built-in theme copies the layout and behaviour of the
   kind of app it's modelled on (where the title, cover, seek bar and buttons
   sit, how titles scroll, how things move), never logos, names or artwork.
   Done first (22 Dec): theme options `titleSpot` (under the cover / top
   left over the art), `titleTags` (words on solid black strips),
   `titleTicker` (a long title runs past without stopping), and the Ember
   themes use them with full-screen art; theme previews are now small Now
   Playing renders built from the same options. Glass is the modern
   phone music app look (owner, 22 Dec): big rounded cover on its own blurred
   colours (`artBlur`), symbol-only controls (`PlayButtonStyle.bare`), thin
   seek line, Liquid Glass panels; still to do for it: the mini player and
   Home/list screens in that style, and the cover shrinking when paused.
   Menus follow the theme (`Theme.menus`, owner asked 22 Dec): Spotify-
   and upload-page-style themes (Midnight, Spotifast, Ember) open "…" as the
   app's own sheet (`SongActionsSheet`, sleep timer as a page inside it);
   Glass and Studio keep iOS's own menus, as Apple's apps do. Midnight is to
   be rebuilt against the current Spotify phone app (owner's screenshots, 22
   Dec): liked = green round check, shuffle on = green with a dot under it,
   output device in green under the controls with lyrics/share/queue icons
   on the right, coloured Lyrics card with share and expand; "…" rows also
   get Lyrics and Remove from this playlist; the queue sheet gets "Playing
   <list>", the device line, an Edit pill, the current song highlighted,
   drag handles, a floating Reshuffle pill and big Shuffle / Repeat / Timer
   tiles at the bottom; Share becomes an in-app sheet with a card preview.
   Every sheet and menu (sleep timer, "…", queue, share, device picker,
   speed, EQ) follows `Theme.menus`.
   Theme sources checked against the current apps (22 Dec): Midnight from
   the owner's screenshots of current Spotify (plan above). Glass against
   iOS 26 Apple Music reports: its Now Playing matches (big cover, blurred
   colours, plain controls, works sideways); its "…" menu now has Like and
   Share side by side at the top; still to copy: the mini player as its own
   floating glass capsule above glass tab "blobs" that shrinks into the tab
   bar while scrolling, and swiping the mini player to skip (already in the
   app). Ember: rebuilt from the owner's 11 screenshots of current SoundCloud
   (22 Dec; leave out ads and upsells). Done: art in a rounded card, title
   and artist on black strips at the top left, round close at the top right
   with the device button under it, like / share / queue / "…" in the bottom
   row, in-app "…" sheet (`Theme.chrome = .uploadPage`). Still to do: the
   "…" sheet header blurred in the cover's colour with a row of round share
   buttons, and rows Like, Play next, Play last, Add to playlist, Start
   station, Go to profile, View album; the mini player as a floating dark
   capsule with a round pause ringed by orange progress, bold title, grey
   artist in capitals, heart; the queue as "Next Up" (centred title, shuffle
   and repeat at the right, "Currently playing", "Playing next" with a red
   minus and drag handles); Library as a plain list with chevrons; playlist
   and artist pages with a centred cover, "Playlist · N tracks · length",
   heart, "…", shuffle and a big play; track rows with artist in capitals
   and length; Search with All / Tracks / Profiles / Playlists / Albums
   tabs and genre tiles; Home as carousels of big square covers. Studio is meant to be 2000s desktop
   iTunes; Spotifast, Photocopy, Red and black and Disc are original looks.
   Next, theme by theme: Studio
   (a desktop library: title, artist and time in a centred top display, the
   cover smaller, buttons in a row of round silver keys), Photocopy (big
   type, hard blocks), Red and black, Glass and Disc, then the Home and list
   screens per theme, then add the new options to shared theme files. Each
   gets a test of where its parts sit, like `testTitleSitsWhereTheThemeSays`.
6a. With local files (owner, 22 Dec): **the rest of what regular Spotify
   plays, not just music.** Podcasts first: the engine already plays
   `spotify:episode:` links (`core/src/engine.rs`), so the work is in the app:
   (the player to aim for is in PODCASTS.md)
   saved shows in Library, a show page (episodes newest first, played /
   unplayed, duration left), resume where you stopped, mark as played, skip
   15 s back / 30 s ahead instead of song skip, speed and the chain as for
   songs, episodes in search results, and "New episodes" on Home. Then
   audiobooks only if the playback core can play them at all (Spotify
   delivers them differently; check before promising). Also: radio /
   song-based mixes if the Web API still offers them, and liked episodes.
   Shows and episodes appear everywhere songs do (queue, CarPlay, lock
   screen, Siri).
6b. Ongoing from now on, iPhone first (owner, 22 Dec): **the official look.**
   The owner: prototype → "open source / homebrew" → now it should look
   official. Plan, in order:
   - A written design system before more screens: one type scale (Large
     title, Title, Headline, Body, Caption with fixed sizes and weights),
     one spacing scale (4/8/12/16/24/32), corner radii (cards, covers,
     buttons, sheets), one set of button styles (primary, secondary, icon,
     pill), and colour roles (text, secondary text, fill, separator, accent).
     Every screen uses only these; a test or lint finds stray numbers.
   - Icons: SF Symbols only, one weight and size per role, filled when on;
     a real app icon and launch screen.
   - Same parts everywhere: one row style for songs, one for playlists /
     albums / artists / shows, one header style for list pages, one sheet
     style, one empty-state style (symbol, one line, one action), one
     loading style (shaped placeholders, not spinners) and one error style
     with a retry.
   - Motion: the same spring for every sheet and card, light haptics on
     like, shuffle, repeat and speed steps, no jumps when lists load.
   - First launch: a short welcome (what the app does, sign-in, pairing)
     instead of dropping into an empty Home.
   - Copy pass: short, the same words for the same thing everywhere.
   - Settings grouped like iOS Settings, with Developer hidden behind a
     long press.
   - Safety notes for people who just want the music (owner, 22 Dec): every
     setting or screen with a privacy or security risk gets a short plain
     footer: what it is, why it matters, what to avoid (set-up link, client
     ID, shared themes, Developer, and later local-file imports). Personal
     details (account, set-up link, client ID, addresses, keys) are hidden by
     default: `Sources/Privacy.swift` (`HiddenValue`, `Redact`,
     `privacyCover()`), tested by `PrivacyTests` and `RedactTests`. Any new
     screen that shows such details uses these.
   - Check it with the screenshot workflow: every screen in light, dark and
     each theme on SE, Pro Max and iPad, side by side.
7. After those, CarPlay in two tiers, one build for both:
   - Tier 1, everyone (free Apple ID, sideloaded): CarPlay's own Now Playing
     screen, driven by the lock-screen info and remote commands already in
     `setUpExtraRemoteCommands` (play/pause, skip, speed button with rates,
     hold skip to change speed, shuffle, repeat, like). To do: try it in the
     car and note which buttons CarPlay really shows.
   - Tier 2, signing with Apple's `com.apple.developer.carplay-audio`
     entitlement (a paid developer account and Apple's approval): a CarPlay
     scene with browse lists (Home, Library, playlists, queue, speed presets).
     The scene is always in the app; CarPlay only shows it when the signing
     carries the entitlement, so tier 1 users lose nothing.
   - The remote commands are on `main` (the old `carplay` branch is deleted).
8. Apple Watch (owner has a Watch SE 40 mm): a small remote first (song,
   play/pause, skip, like, speed presets on the Crown), after a tiny test app
   proves a sideloaded watch app installs with a free Apple ID.
9. (Built 22 Dec: `SoundQuality.swift`, `set_quality`.) Sound quality choice: Settings
   picker, one for Wi-Fi and one for cellular, plus Automatic. The core can ask
   for 96, 160 or 320 kbps (`Bitrate`; there is no 280) and falls back to
   another when a song lacks it. Today `engine.rs` always asks for 320. To
   settle: switch from the next song, not mid-song; whether a kept 320 copy
   plays when a lower one is chosen (it should, it costs no data); old copies
   leave by the cache's usual oldest-first rule.
10. Later: themes with special layouts (Media Player, click-wheel), artist top songs, stats, device control, Spotify Connect,
   playlist song removal, offline favourites, PC speed sync (only if the owner says).

## Order of runs: app build first, tests after (22 Dec)

Pushing main and screens together lets the eight test shards take every
free Mac; the app build then waits and GitHub drops it after 15 minutes
(it happened twice on 22 Dec). Push main, wait for the Build run to
finish, then `git push -f origin main:screens`.

## Saving songs (owner, 22 Dec)

The like button works as Spotify's (owner corrected, 22 Dec): every tap
saves to Liked Songs if it isn't there yet and opens "Save in" at once,
Liked Songs ticked (`SaveInSheet`): search, New playlist, Liked Songs first, a tick on
every place the song already is (playlists known from their saved song
lists), tick many, Done saves all with Undo, sort (Recents, A–Z, Recently
added to), a "Recently added to" section, song counts, each playlist's own
cover. Spotify-style themes show a plus that becomes a green tick. Tested by
`testLikeThenSaveInManyPlacesWithUndo`. The lock screen and CarPlay like
button still only likes / unlikes (they can't show a sheet). Every other
picker should reach this level: the speed sheet, the equalizer presets, the
theme editor's choice lists and the device list.

## Now Playing from the owner's current Spotify screenshots (22 Dec)

Done (branch `now-playing-live`, then main): the lyric being sung, big and
bold between the cover and the title (`LiveLyricLine`, `Theme.liveLyric`,
on for Midnight; other themes may turn it on); tapping the cover opens it
full screen on black (`ArtViewer`) with an X, Go to album, and a 3D tilt
that follows the finger (all themes). Still to do: the save button as ⊕
(tick when saved) for Midnight everywhere; the top centre showing the
source ("'query' in Search", "Playing recommended tracks"); with Canvas on,
the video fills Now Playing behind everything, the lyric line stays, a small
cover sits left of the title with X (hide Canvas for this song) and ⊕ on
the right, and tapping the video fades the controls away to an immersive
view (video, lyric line, thumbnail, title, X, ⊕, a thin progress bar), tap
again to bring them back; "Switch to video" for songs with a music video is
probably not possible (no video playback in the core).

SoundCloud's two moving parts (owner's screenshots at 0:00 and 2:11), done
as theme options, on for Ember: `waveScroll` (the playhead and time box
stay mid-screen, the waveform, three screens long, slides left under them;
dragging the waveform scrubs, left on, right back) and `artDrift` (the art
zooms 1 → 1.35× and slides to one side over the song). Both run off the song
position, so they follow speed, stop on pause and jump on seek; drift is off
with Reduce Motion. Canvas videos must drift the same way when built.
The fixed waveforms stay choices of their own (owner, 22 Dec); sliding is an
extra on top. Instead of comments, `waveBubbles` (Ember) puts synced lyric
lines on the sliding waveform: a small note mark rides at each line's time
and the line being sung pops up in a bubble at the playhead (no bubbles for
songs without synced lyrics). Still to do: a theme editor choice for where
the waveform sits (under the cover / at the bottom), and these options in
ThemeSpec so shared themes keep them.

## Canvas (looping song videos): built 22 Dec, not yet seen on a phone

`CanvasStore` asks for the link over the playback connection (no Web API
budget), only while Now Playing is open and after 1.2 s on a song; videos
and "has none" answers are kept in Caches/canvas (200 MB, a week for "none").
`CanvasBackdrop` fills Now Playing on every theme (Ember: inside its card;
Disc: behind the disc; wide screens: where the cover is). The small cover by
the title switches to the cover and back; tapping the video hides the
controls. It follows the song's speed and pauses; off with Reduce Motion,
still in Low Power Mode, never downloaded in Low Data Mode. Settings:
Canvas on/off, only on Wi-Fi. The notes below are the plan it came from.

Not in the public Web API, but the playback core already speaks the same
channel the official apps use: librespot's `get_extended_metadata` with
`ExtensionKind::CANVAS_V1`, and `canvaz.proto` (`EntityCanvazResponse`, a
video URL per song) is already compiled in `core/vendor/librespot`. Risks:
unofficial, so it can stop working when Spotify changes it (the app falls
back to the cover); account risk is the same as the playback core's.
Costs: a few MB of video per song the first time (cache them), and video
decoding uses some battery. Plan once the owner says go: a one-song proof
first (log only whether a URL comes back, never the token); then muted
looping video behind or in place of the cover, tap the cover to switch
video / art (remembered), Settings: Canvas on/off and Wi-Fi only, pauses
with the music, follows playback speed, themes decide where it shows.

## Owner's first look at the SoundCloud build (22 Dec)

"A HUGE improvement" but: the art cropped too far (a square cover filling a
tall screen loses over half of it) — now the whole cover sits full width at
the top over a blurred copy, and the drift is gentle (`ArtDrift.maxZoom`
1.12, `maxShift` 5%; Canvas must use the same limits). The waveform lyrics
felt off (marks bunched, bubble on the marks, the same line as the lyrics
card) — now marks are thinned to 16 pt apart and small, and the bubble shows
the coming line riding in from its mark, fading at the playhead. The lyrics
card showed a half-cut line above the sung one — now the sung line sits at
its top. Raw engine errors now read plainly (`AppModel.plain`); a song with
no Canvas says so.

Then (owner's idea): the dots became a continuous lyric lane (`LyricLane`,
`LyricSpan`): one segment per line, as long as the line lasts (up to 8 s),
gaps where nobody sings, the sung one lit and its words shown once above;
the lyrics card then starts at the next line (`GlideLyrics.lead`).

## One tile per theme, Appearance picks light or dark (owner, 22 Dec)

Themes with both looks share `Theme.family` ("ember", "studio"); the picker
shows one tile, its picture split corner to corner (light top-left, dark
bottom-right). Choosing the tile saves the family id, and
`Theme.current(id)` picks the look from Appearance (Auto / Light / Dark at
the top of Themes; Auto follows the phone, checked each time the app comes
back). A saved specific look ("ember-night", older choices, `-theme` in
tests) stays that look. Custom and shared themes stay single tiles.

## The output button shows the device (owner, 22 Dec)

Was Apple's AirPlay glyph in fixed green. `RoutePicker` now draws the
current device's icon (`model.outputDevice`: headphones for Bluetooth
headphones such as an XM5, AirPods icons, a speaker for named speakers, a
car, AirPlay only for AirPlay, the iPhone when on the phone) in the theme's
`switchOn`, over a clear `AVRoutePickerView` that still opens Apple's
picker. Same source as the mini player's green device name.
`OutputIconTests`. Next, if the owner agrees: one picker with this phone's
outputs and Spotify Connect devices (`/me/player/devices`, transfer).

## Sign in on the phone, no computer (owner, 22 Dec)

Owner was signed out away from home: the set-up link only comes from the
PC app. Now `Engine.start_phone_sign_in` uses Spotify's device-code sign-in
(librespot-oauth `DeviceAuthClient`, the desktop client id, scope
`streaming`): it returns a short code and Spotify's pairing page; the owner
approves there (password goes to Spotify only) and the engine signs in with
the token, saving reusable credentials like the set-up link does (Keychain
too). `PhoneSignInSheet` (code, page in SFSafariViewController), `SignInCard`
on Home when `needsSignIn`, and a button in Settings. Demo: `-demoSignedOut`.
`testSigningInNeedsNoComputer`.

## Lyrics agree everywhere (owner, 22 Dec)

Owner: the live line, the Lyrics card and the lane disagreed; full screen
was right. Causes: every lyric view made its own `LyricsStore` and looked
the lyrics up itself, so one could get Spotify's timing and another LRCLIB's
(a line or two apart); and the card was set to show the next line when the
lane was on. Now `LyricsStore.shared` is the only store (one lookup per
song, in its own task so a closing view can't cancel it), the live line uses
`current(at:)` like the card and full screen, and the card shows the current
line. `LyricsAgreeTests`.

## Spotifast in Spotify's device list (owner asked for both ways, 22 Dec)

`core/src/presence.rs`: a second session (same saved sign-in, same client
id) runs librespot's `Spirc` with a silent "shadow" `Player`
(`PacedSilence` sink paces at real time, 96 kbps to save data), named
"Spotifast", Smartphone. Isolated from the real player: if it fails, music
doesn't. Swift: after sign-in `setConnect(on:)` (Settings > Spotify Connect,
default on); `.playing` calls `connectFollow` (uri, playlist/album context,
position), `.paused` `connectPause`, seeks `connectSeek`, and every 10 s
while playing it re-syncs the position (speed changes drift). The shadow's
own Playing/Paused events not answering us (`Ours.is_echo`, 4 s) become
`ConnectPlay` (PC sent a song: play it for real here, with context via
`/me/player` when allowed) or `ConnectPause` (PC took it: pause here).
Doesn't carry over: songs you queued in Spotifast, smart shuffle order,
Liked Songs as the context (the PC gets the song alone), speed/reverb.
Keeping it in step (owner: swapping worked but the PC didn't show what
Spotifast played): Presence tracks whether "Spotifast" is the active device
from `watch_cluster_state`; while it isn't, Spotify ignores play/seek, so
`follow` re-activates and reloads. Causes fixed: presence started after the
song and only ever got seeks (now `ConnectReady` → `tellConnect`), and the
10 s re-sync only seeked (now follows). Also told: shuffle/repeat
(`connect_modes`), phone volume (`connect_volume`), speed (the silent sink
paces at the playing speed, `connect_speed`). The other way: when another
device plays, `watch_player_state` → `ConnectElsewhere` → `model.elsewhere`
and `ElsewhereBar` in place of the mini player (song, cover, live progress,
play/pause there via Web API, "Continue here"). Tapping the bar opens `ElsewherePlayer`
(cover, live seek bar, previous/play/next, Continue here); while
`controlsElsewhere`, `togglePause`/`next`/`previous`/`seek` and the lock
screen work the other device via the Web API, and the lock screen shows its
song. "Continue here" only shows when another device really plays
(`offersContinueHere`), and Spotifast's own entry is left out of the list
(`isSelf`). Name in Spotify's list: "Spotifast iPhone"/"Spotifast iPad"
(`defaultConnectName`), or the owner's own from
%USERPROFILE%\.spotifast-device-name, packed as `device-name.txt` by
get-latest-ipa.ps1 and checked by privacy-check.ps1. Queue (owner queues on the PC, then
switches to the phone): `continueHere` reads `GET /me/player/queue`
(scope user-read-playback-state) and `splitQueue` finds where the
playlist's own order starts, so only songs queued there become Spotifast's
queued songs (unmatched, e.g. shuffle on there: Spotify's next songs all
come first). Other way: handing over (Play on, or the PC taking it via
Connect) posts `queuedHere` to `POST /me/player/queue` in order.
`QueueHandoffTests`. Still not shared: smart-shuffle order, songs past
Spotify's ~20-song queue list, removing or reordering after the handoff, speed as
such (Spotify's apps always show 1×; progress keeps pace by re-syncs),
reverb/EQ. `ElsewhereTests`, `testAnotherDevicesPlaybackShowsLive`, Rust
`another_devices_position_moves_while_it_plays`.
Untested on a device: needs the owner to try PC ↔ phone.

## Editor: every option, other screens (owner, 22 Dec)

`ThemeSpec` now carries every Theme option (titleTags, titleTicker, menus,
chrome, liveLyric, waveScroll, artDrift, waveBubbles), so the editor can
make any built-in look; `EditorCoversEveryOptionTests` round-trips each
built-in through the spec. Editor chips: Seek has Scrolling and Lyric lane,
Cover has Art drifts and Card layout, Text has Live lyric, Tags, Scrolls,
Buttons has Big menus. A Playing/Library/Album/Home switch above the canvas
(`CanvasScreen`, `ScreenCanvas`) shows the theme there with the mini player
and tab bar; touching parts picks tools as on Now Playing (row titles: Text,
second lines: Buttons/dim, tiles: Cover, accent bits: Seek). Owner said the
phone-side handoff is enough: no Connect presence.

## Play on: this iPhone and your Spotify devices (owner OK'd re-approval, 22 Dec)

The output button opens `DevicesSheet`: this iPhone (current output, Apple's
`AVRoutePickerView` for Bluetooth/AirPlay), "Continue here" when another
device is playing (pauses it, plays the same song and playlist/album here
at its position via `continueHere` and `startAtMs`), then the Spotify
devices from `/me/player/devices`; picking one hands over at once (owner:
no confirmation tap; confirmations only where it can't be undone or touches
the account), via `playThere` (context + offset + position), and pauses.
New scopes `user-read-playback-state`, `user-modify-playback-state`; the
granted scope is now kept (`Stored.scope`) and an older sign-in shows
"Connect again" in the sheet (`canUseDevices`). Spotify Premium needed.
Spotifast in Spotify's own device list: see the section below.

## The keyboard goes away (owner, 22 Dec)

It stayed up after switching from Search to Library. `Keyboard.hide()` runs
on a tab change, opening Now Playing, Settings or Save in, pushing a page
(`PageStack` path, `CleanBack.onAppear`) and any sheet (`cleanTaps`);
`.scrollDismissesKeyboard(.immediately)` on the root and on sheets lets a
scroll put it away. Return (Search/Done) closes it as before.
`testKeyboardGoesAwayWhenLeavingOrScrolling`.

## Short gaps mid-song (owner, 22 Dec)

Owner: the music stops for about a second mid-song. Causes found: the ring
between librespot and iOS held only 2 s of decoded sound, and librespot read
only 5 s ahead in the download, so one slow patch of signal (or decoding at
2× speed) emptied it. Now: ring 10 s (`RING_SAMPLES`), downloads read 30 s
ahead with a higher prefetch threshold (`engine::fetch_ahead`, set before
the first song; start-up read-ahead left at 1 s so songs start as fast).
Any gap left fades out and back in over 10 ms (`audio::soften`). The engine
counts gaps (`Engine.gaps()`); Settings > Developer lists recent ones with
a likely cause (`GapCause`: headphones/output changed in the last 5 s,
offline, else slow download). A Bluetooth codec switch stops AVAudioEngine
and restarts it (`AudioOut.restart`); that gap can't be avoided, only named.

After a gap the sound waits for a second's worth before it goes on (`ENOUGH`,
at most `HOLD_MOST`): one slow moment was two or three stops (build 225's log).
The day log says how long each gap was, where in the song, and whether
Spotify's connection had just dropped.

Most "gaps" up to build 240 weren't downloads: 51 of build 225's 61 came right
after a pick. The player waits for room in the full ring with the old song's
last packet in hand, and that packet went in after the ring was emptied: a blip
of the old song, then silence counted as a gap. `RingSink::write` now looks for
a flush before each try. A test of a race has to try many moments: the first
one always hit the harmless one and passed without the fix.

Why Spotify's connection drops (log to 27 Dec): 34 of 50 `ConnectionReset`s came
within 8 s of an odd minute after connecting, which is when the Pong goes out
after 60 s of silence. Likely a router forgetting a silent connection; not proven.
Since the build after 240 the socket sends a TCP probe every 30 s (`STILL_HERE`).
Check the next log: odd-minute resets should be gone. If not, look elsewhere.

A pause from Spotify Connect isn't always another device taking over (CarPlay
connecting, 26 Dec): queued songs go only to a device that is really playing.

Things asked of another device (`SpotifyAPI.ask`, `oneByOne`) say so when they
don't happen. Queued songs wait up to 7 s for a device that isn't ready; it
used to be one refused request for each song, and the songs were gone.

## Saved ticks on rows; modern album, artist, playlist pages (owner, 22 Dec)

Every `TrackRow` shows `SavedMark` (tick on `menus == .sheet` themes, heart
on the rest) when the song is in Liked Songs; tapping it opens Save in.
`LikedCache` gathers rows' asks for 150 ms and checks 40 per request
(`likedMany`); `setLiked`/`relike` and `.savedPlacesChanged` keep it live.
Demo: `-demoLiked` starts songs ending in 3 saved.

Pages opened from elsewhere (`model.openItem`) push into the current tab's
`PageStack` with a back button; no more sheet with Done. `ItemView`:
- album/playlist: cover at 68% width (max 320) over the cover colour, title,
  round artist/owner photo plus names (artists link), "Album · year · N
  songs · length", then add to library (`itemSave`, not on your own
  playlists or Liked Songs), more menu, shuffle, play. Find field only on
  playlists and Liked Songs.
- artist: picture 340 pt under the bar with the name over it, followers,
  Follow/Following, Popular (5, See more for 10, numbered), then
  `ArtistShelves` (Albums, Singles and EPs, Compilations, Appears On).
- `api.pageInfo`, `isSaved`, `setSaved` (library URIs first, older
  endpoints as fallback).
Skipped: download (the app can't), related artists (Spotify closed that
API to new apps), the mini cover preview button. Followers may be missing
if Spotify stops sending them; the line then hides.

## Now Playing scrolls to the Lyrics card, as Spotify (owner, 22 Dec)

Upright, Now Playing fills the screen less a 64 pt peek
(`NowPlayingView.lyricsPeek`), so the cover is nearly full width (up to
560 pt); the Lyrics card sits below, its top showing, and the page scrolls
down to it. Pull-to-close works only at the top of that scroll. Sideways
and wide screens keep the card beside the controls. The theme test checks
the card's top is in the bottom fifth and the cover near full width.

## The theme editor is a canvas, not a form (owner, 22 Dec)

Owner: "too wordy, not visual", like Wallpaper Engine or MS Paint. Now a big
live Now Playing (`EditorCanvas`) is the canvas; touching a part (background,
cover, title, seek bar, buttons) selects it (dashed outline) and opens its
tray below: swatches plus the colour wheel (`SwatchRow`), styles as pictures
(`PictureChip`, `LayoutPicture`, `PlayPicture`, `SeekPreview`), a corner
slider. Drag the title up/down to move it top / under the cover. Undo/redo
(60 steps, a slider drag is one step) and a sun/moon light-dark switch at
the top; Start (templates), share, delete and tile colour under More.
Still to do: a custom theme with both looks (edit light and dark of one
theme, shown as one split tile), pinch to resize where it makes sense.
`testEditorPartsOpenTheirToolsAndUndoWorks`.

## Artist names open the artist (owner, 22 Dec)

Songs and albums keep every artist (`ArtistRef`). The album header's names
are links; Now Playing's artist and every "Go to artist" ask which artist
when a song has several. Song rows keep "Go to artist" in their menu rather
than a tappable name (a tap on a row plays it).
`testAlbumHeaderArtistOpensTheArtist`.

## A control's drag is never the screen's swipe (owner, 22 Dec)

Dragging the disc's ring pulled Now Playing down (the left of the ring runs
up and down). Now any drag on a control sets `ControlDrag.active` (seek bar
in every style, the ring; `.claimsDrag()` for anything new) and Now Playing's
pull-down and swipe-to-skip ignore that touch. The lyrics page closes only
from its header band; the queue and speed sheets are system sheets.
`testSeekingNeverPullsNowPlayingDown` drags each theme's seek bar both ways,
including mostly downward.

## No hidden gestures (owner, 22 Dec)

A new user must see that something can be dragged, swiped or held. Rows that
move show `DragHandle` (three lines, as Spotify and SoundCloud do) and the
list shows a one-time `GestureHint`: done for the queue and speed presets
(`testQueueShowsDragHandlesAndATipOnce`). Still to check: long-press menus
on song rows (a visible "…" on each row), the theme tiles (have "…"), the
equalizer, swipe-to-skip on the mini player, and the lyrics' tap-to-seek.

Save in from anywhere (owner, 22 Dec): the saved tick or heart on Now
Playing (every theme) and the mini player's new save button open Save in.
`AppModel.nowTrack` builds the song from what's playing when the queue
doesn't match it; before, a mismatch fell through to unliking.
`testSaveButtonOpensSaveInOnEveryTheme`.

## Own items: delete, rename, copy (owner, 22 Dec)

Every item the owner makes can be deleted, renamed and copied wherever it
fits: long press, a visible "…" button, and edit mode in lists, with a
confirm and Undo. Built-in themes can only be copied. Done for themes
(`testOwnThemesRenameDuplicateDeleteAndUndo`); speed presets have swipe
delete and edit mode, still to add: Undo and rename. Queue items have swipe
remove with Undo. Local files and playlists get the same when built.

## Rules still in force

- **Privacy (owner, 21 Dec): the repo is public.** Never write the owner's
  name, the private app name, game theme names, emails, PC paths, device names,
  Apple IDs or team IDs into the repo, commit messages, branch names, issues or
  build logs, and add no setting or switch that would (no repo variables for
  the app name, no build step that prints it). The private parts live only on
  the PC, in `%USERPROFILE%\.spotifast-app-name` and
  `%USERPROFILE%\.spotifast-themes.json`; `tools/get-latest-ipa.ps1` uses them
  after downloading. Every build runs `tools/privacy-check.sh` and fails if
  something personal shows up. Before pushing from the PC, run
  `tools/privacy-check.ps1`, which also checks for the private words without
  printing them. Don't remove or weaken either check.

- the owner, 20 Dec: nothing builds unless it was checked first. Push only
  CI-green, checked batches; work on a branch, merge to `main` when green.
- Never log the pairing key. Don't restart the PC app without asking.
- Don't message other sessions. One session per checkout: two sessions in
  this folder on 20 Dec switched branches under each other.


## Queued songs play once; swiping shows the next cover (owner, 22 Dec)

Queued songs stayed in history, so Back replayed one. `QueueState`
(Sources/QueueRules.swift) now moves the queue: a queued song that played
leaves it (`nowQueued`), Back from or after one lands on the playlist's song
before, and queued songs skipped by a jump are dropped. `next`, `previous`,
`jump` (queue screen), the lock screen and Connect all go through it.
`QueueRulesTests`. Dragging the cover shows the song it would change to
beside it (`NeighborCover`, `model.upNext`/`upPrevious`) on classic, disc
and full-art; the mini player shows that song's cover and name while swiped.


## Album colour in the theme editor (owner, 22 Dec)

Every colour row (background, tiles, text, dim, accent: the accent also
colours the waveform/seek bar, play button and ticks) has an "Album colour"
chip first: the spec stores "album" for that colour. `ThemeSpec.theme()`
uses a plain stand-in and records `coverRoles`; `CoverThemed` (wraps
RootView) applies `Theme.followingCover(CoverTint.shared.color)`, the
cover's average colour, set in `setCover`, so only album colours change and
they change with the song. Theme files accept "album". `AlbumColourTests`.


## After handing a song to the PC (owner test, 22 Dec)

Owner handed a song over at 1:30: the PC started it from the top, and
Spotifast's Now Playing stayed on its own paused song with no sign of the
PC. Now: `handedOff` (Play on, and the PC taking it through Connect) shows
the other device at once, checks after 1.5 s via `/me/player` and seeks the
PC if it's more than 4 s off (`handoffPosition`, `needsHandoffFix`), then
`watchElsewhere` polls `/me/player` every 4 s while the phone isn't playing
(so the remote state shows even if Connect's live updates don't come; also
started after sign-in). Now Playing shows `ElsewherePlayer(embedded:)`
while `controlsElsewhere`. `HandoffPositionTests`.


## The phone as a remote: the full Now Playing (owner, 22 Dec)

The bare "Playing on BRAIN" page is gone. While another device plays and
this phone doesn't, `mirrorElsewhere` keeps this phone's song aside
(`localShown`) and puts the other device's song, cover (so tint and album
colours follow), duration, position (moved by the ticker), shuffle and
repeat (`showingModes`: no side effects) into the model's own fields, so
the theme's Now Playing, lyrics (live line, card, full screen), the lane,
the mini player, Save in/heart (`nowTrack` = the remote track), "…" and the
lock screen all show it. `audible` drives play icons and motion. Controls
route to the Web API while `controlsElsewhere`: play/pause, next, previous,
seek, shuffle, repeat, add to queue (to that device's queue), volume
(`RemoteStrip`, with Continue here). Speed is hidden. The queue screen shows
`RemoteQueue` (Spotify lets apps add, not move or remove). When the other
device stops, `endMirror` puts this phone's song back. `RemoteMirrorTests`.


## Hearts and ticks have one source (owner, 22 Dec)

Now Playing's heart was empty for a song playing from Liked Songs. Now
Playing and the mini player each asked Spotify once per song and kept their
own answer, so one failed check (weak signal), or an unreadable reply taken
as "no", left it empty, while Liked Songs rows assumed saved. Now every
heart and tick reads `LikedCache`: Now Playing and the mini player through
`model.nowLiked`, plus rows, the touch-and-hold menu (`LikeMenuButton`) and
Save in. The Liked Songs list wins over a single check: `TrackLoads` feeds
it with `list(_:complete:started:)`, the list saved on the phone is read at
launch, and a check that disagrees loads the list once. Failed checks retry
after 2, 6, 20 and 60 s. Now Playing's "…", Share and Save in use
`model.nowTrack`, so with the phone as a remote they act on the other
device's song (they used this phone's). The lock screen has no heart.
`LikedCacheTests`, `testSongsFromLikedSongsShowSavedOnEveryTheme`.


## Storage (owner, 22 Dec: 2.38 GB of Documents & Data)

The caps then were 2 GiB of songs plus 300 MiB of covers, the same on every
phone, with the songs in Application Support, which iOS never clears. Now
songs and waveforms are in Caches/Spotifast (`move_old_cache` moves older
builds' files, once). The room for songs is a twentieth of the free space,
100 MB to 2 GB, or the size picked in Settings > Storage (`SongCacheSize`);
covers get 150 MB. The least recently played songs go first: `Cache::file`
in the vendored librespot marks a file as modified when played, since iOS
doesn't reliably keep access times, and `Cache::set_size_limit` is ours too.
At launch, half-downloaded `.tmp*` files are removed, and lyrics older than
30 days and song lists older than 60. Clear cache keeps the sign-in, themes,
settings and queue. Reading the saved sign-in no longer scans the songs.
Tests: `the_song_cache_moves_shrinks_and_clears`, `StorageTests`,
`testStorageShowsItsSizeAndClears`.


## Liked Songs wouldn't load (owner, 22 Dec, on cellular)

Found by reading, not proven on the phone: a heart whose check disagreed with
the Liked Songs list never kept the answer, so every redraw asked Spotify
again, and other-device polling ran every 4 s even while paused. Too many
requests make Spotify refuse the app, and Liked Songs (50 a page, all pages
at every opening, saved only when every page came) suffers most. Now:
`LikedCache` leaves an unsettled song alone for 5 minutes; checks nobody waits
for are sent as `background` and keep quiet while Spotify asks for it; a long
"slow down" fails at once with how long; a request answers within about 45 s.
`TrackLoads` keeps the songs that came (`.part`), loads only the first page of
Liked Songs when nothing changed, and retries when the signal is back. Song
lists moved to Application Support (`TrackStore`), so neither iOS nor Clear
cache empties them; Disconnect does. `LoadingNotice` offers Try again after
8 s on every list that waits (playlists, Liked Songs, albums, artists, search,
devices, the other device's queue). The crash that day has no known cause:
`CrashNotes` (MetricKit) now records why iOS closed the app, in Settings >
Developer: reliability. Covers in memory go on a memory warning.
Tests: `TrackLoadsTests`, `LikedCacheTests`, `testAStuckListOffersTryAgain`.


## Spotify's limits: one budget (owner, 22 Dec: shut out for 20,000 s)

Spotify's "Quotas & Rate Limits" page: the count is per developer account
(all its apps, so the PC app with the same client ID counts too), not per
Spotify account. A burst gives a 429 for seconds; a used-up quota
(`QUOTA_EXCEEDED`) covers one group of endpoints and can last hours; asking
for several items by ID may count each one. Playback is a separate connection.

Heavy users found in the history: every page of Liked Songs at every opening
(c07ee6c, 20 Dec), a check for every song row shown (51c2544, 22 Dec 05:19),
`/me/player` every 4 s while paused here (6fd4f6f, 22 Dec 07:17), and repeated
heart checks (9879e9d, 22 Dec 08:54). Which one used up the quota isn't known.

Rules now, for any new code:
- Every Web API call goes through `SpotifyAPI.send`, which asks `RequestGate`:
  15 per 30 s and 240 an hour, of which 5 and 30 in the background. A 429 is
  kept across launches and nothing is sent to that group until it's over.
- `LimitError` is never a reason to try another endpoint.
- Hearts and ticks read the Liked Songs list on the phone, no request.
- Lists load again only when 2 min (Liked Songs), 10 min (playlists) or
  30 min (the library) old, and only the first page when nothing changed;
  pulling down loads everything. Artists, albums and songs are kept an hour.
- The other device is looked at when its song ends or every 2 min.
Tests: `RequestGateTests`, `TrackLoadsTests`, `LikedCacheTests`.

## The theme editor shows the real screens (owner, 22 Dec)

The preview was a drawing and didn't match: "Lyric lane" could be lit with no
lane anywhere. `PhonePreview` now hosts the app's own `NowPlayingView`,
`LibraryView`, `ItemView` and `HomeView` at the phone's full size and shrinks
the picture. Never draw a stand-in for a screen there again.

- It uses the live `AppModel` (song, cover, position, lyrics), or
  `AppModel.sample` when nothing is playing.
- `\.previewing` is on inside: no Web API requests (`SpotifyAPI.has` lets the
  album page use answers already kept), no change to the sheet around it.
- `.editorPart(tool, id)` on a real view makes it touchable in the editor. A
  new part of a screen needs only that.
- `ThemeSpec.settle`: options that need another one bring it (lane → sliding
  mirrored waveform; arc → disc; drift → full art), and ones that can't show
  are switched off. A lit option can always be seen.
- The button beside the screen switch shows the theme at full size.
- `PreviewTests` compares preview and real screen, picture against picture.

## The disc is a CD or a record, and turns only while the song moves (owner, 22 Dec)

- `DiscFace` is the only drawing of a disc (Now Playing, the swipe's next
  disc, theme tiles, the editor). `Theme.discStyle`: `.cd` (default) or
  `.vinyl`; both are in the editor's Cover tools.
- It twitched while a song was marked playing but wasn't moving: the position
  was guessed ahead for 0.3 s and snapped back at each tick. The guess is
  gone. `PlaybackClock.moving` says whether the position really advanced, and
  `DiscSpin` eases the turning up and down and never turns back. Drive any
  new motion the same way, never from `playing`.
- Sharing a theme dropped ten options (lane, live lyric, tags, card layout…).
  `ThemeFile` now carries all of them; `testSharingKeepsEveryOption` checks.

## Crashes and slow songs (owner, 22 Dec evening)

The owner's 7:29 PM crash is known: his report's addresses, matched to that
build, show the main thread in `Engine.sign_in` letting go of the old player,
which waited for its thread, which waited for a song still loading. iOS closes
an app that hangs 10 s. Third point below. `stop_presence` does the same for
the Connect copy. Never let go of a `Player` on the caller's thread.

Found by reading the code; the first two are reproduced in tests. None is
proven to be the owner's crash: the new note in Settings > Developer:
reliability says how the app was doing when it closed.
- A song whose download died mid-song stayed "playing" and reported "ended"
  in an endless loop until memory ran out. It now ends once, and
  `finishWhenHeard` carries on from the same spot (`EndGuard.cutShort`).
- librespot called `exit(1)` in eleven places, closing the app with no crash
  report. Vendored copy: the song stops instead. Never bring these back when
  updating librespot (`grep "exit(1)"` in core/ and playback/player.rs).
- Reconnecting dropped the old player on the main thread, which waited for its
  download. It is dropped on a thread of its own; `RingSink` hands over.
- `LastRun` notes memory, front/back and Canvas every 10 s of music.

Slowest of all: every start went to 0:00 with `decoder.seek(0)`, which for Ogg
searches the whole file by halves: 8 downloads one after another before the
first second, now 2 (`a_start_needs_no_search`, run by hand with
`SPOTIFAST_OGG`). Real seeks ask for all those parts at once
(`fetch_for_start`), and the key and the file are asked for together. Settings
> Developer: reliability lists each start's steps (`load_steps`).

Slower: the silent Spotify Connect copy downloaded and decoded every song a
second time and asked for a second key. `PlayerConfig::silent` needs only the
song's length. Also: the next two songs' starts are fetched ahead
(`Engine.prefetch`), Canvas waits for 5 s of sound (`soundIsAhead`) and runs
at background priority, album/artist answers are kept a day (`AnswerStore`),
and the burst budget is 30 per 30 s (the hour's 240 is unchanged).

A song never sits on a spinner (`LoadRule`): after 5 s it says why, after 12 s
it's tried over a new connection (twice), then the next song, and if that one
fails too it stops and says so. Settings shows the sign-in's state, not the
song's (`signInStatus`); a sign-in with no answer for 45 s is tried again.

Canvas looks like Spotify's: no wash, dark only behind the text, no live lyric
line over it. Compared side by side by the owner (22 Dec, 8:06 PM): the top bar
stays, only the name in it; near-black from the middle down; a white play
circle; the song's length at the right; left alone 5 s, or tapped, only the
top bar and one row at the very bottom stay (`CanvasIdle`). Only the switch in
Settings turns it off: not Reduce Motion, not Low Power Mode (the owner's
choice). Speed: 1.15x for anything faster, 0.85x for anything slower.

The other themes have a Canvas look of their own (`CanvasLook`, picked from the
theme's parts, so custom themes get one): card (Ember), melt (Glass), panel
(Studio), slab (Photocopy), stage (Red and black). Same fade and tap for all;
the Disc keeps its disc. Pictures: `canvas-*` and `canvas-idle-*` in the tests.

Dynamic Island, lock screen, Control Center: Apple's own player only, never a
Live Activity (the owner's rule, 22 Dec: it would push a gym timer out of the
Island). `keepSystemPlayerRight` checks once a second that Apple shows the song,
speed and spot really heard. A like button there replaces Previous: left out.

Freeze of 22 Dec, 10:13 PM (Play in the app, Pause on the lock screen, the
reverb ringing out): signing in again after a dropped connection, the old player
said "stopped" and the app believed it. Its events are dropped now. iOS shows
"playing" for as long as the sound output runs, so `SoundRest` turns it off when
nothing plays, and drops the echo in a stall, a seek or a song change.

Theme editor > Test (`TestMode.swift`): a second `RootView` over the editor
wears the theme through the environment. The theme is never set, so there is
nothing to undo. `inFront` keeps the app underneath from answering sheets.
Not there yet: long titles and a loading song on demand.

From the 24-hour log (23 Dec): a "gap" after every hand-picked song was the old
song's last packet, decoded after the ring was emptied; the sink drops sound
until the player has taken up the load or seek (`move_asked`/`move_waiting`).
Those false gaps also marked the signal weak, which is what turned Automatic
down to 160. A dropped connection is replaced under the player
(`Player::set_session`, `kept_playing`), so the song plays on; the log says why
it dropped (`lost_reason`). Quality follows a connection only after 10 s
(`SettledConnection`). Followed artists need `user-follow-read`: older sign-ins
don't ask. Every build has its own number (the Build run's), and the log's first
lines say how the run before ended.

A playlist never gets lost by itself (22 Dec, 9:17 PM): the silent Connect copy
moved on in its own order when a song ended, the app took that for the PC
sending a song, and with Spotify refusing the playlist it played that song
alone (`play(link:)`). Now only a real request from another device counts
(`asked_by_others`, `Asked`), and a handed-over song keeps the queue
(`QueueState.take`). `play(link:)` is for pasted links or an empty queue.

A liked state that isn't known shows a dotted ring (`LikeIcon`), never a plus:
an old copy of Liked Songs can say "saved" but not "not saved".

Page headers draw their own bar (`ItemView`, `clearTopEdge`): iOS 26's effect
behind the bar cut the artist's picture. The test phones run iOS 18, so only
the `scroll-new-ios` shard sees such things; it now runs `ThemeEdgeTests` too.

## Day log (`DayLog.swift`)

Settings > Developer: day log shares a text file: every timed wait with its
network and quality, stalls, drops, pauses, held-back and refused requests,
freezes, memory, battery and heat. Never names of songs, lists, searches,
accounts or devices. Add a line for any new thing that can go wrong.

`DeviceNotes.swift` ("Detailed log", off by default) adds the sound's route,
CarPlay, a paired watch, interruptions, locking, outside buttons and iOS putting
the app to sleep. Kinds of device, never names.

Room on the phone (`Storage.upkeep`, at launch and every ten minutes): songs as
picked, covers 150 MB, Canvas 200 MB, lyrics, answers and waveforms 20 MB each,
log 2 MB and a week, one crash report up to 5 MB. Under 500 MB free, songs give
room back and no Canvas is kept. New files need a limit there too.

## Speed against spotifast-mobile (read 22 Dec 2026, its 0.4.0, MIT)

From its code, not timed on a phone. No code copied.

- Taken as ideas: a playlist's `snapshot_id` says whether its songs changed (`TrackLoads.Version`); recent answers are kept (`SearchAnswers`); search waits 0.35 s.
- Ours does already: loads the picked song straight away (theirs first asks Spotify for the whole playlist's context), keeps played audio and covers on the phone (theirs streams them again after closing), shows state by events (theirs looks twice a second).
- Theirs plays 160 kbps, half the data of our 320: on a weak signal its first sound can come sooner. Ours can now be set to that, or to Automatic.
- Not taken: reading artist pages, libraries and playlists over the playback session to spare the Web API limit.

## What people want: the second batch

The owner said yes to the whole list, if every default suits a typical listener and tools for a few stay out of the way.

- **Two app files from every build.** `Spotifast.ipa` is the plain one. `Spotifast-widgets.ipa` also holds the
  widget extension (`Widgets/`), which takes a second App ID. Widgets only open a place in the app (`WidgetLink`);
  they read nothing of the app's, so no App Group is needed. The app hides the lyrics setting when the extension is missing.
- **Lyrics Live Activity** (`LyricsActivity`): off by default, as it shares the Dynamic Island with other apps' timers.
  Sends only changes, at most once a second. iOS starts one only while the app is open. Not yet seen on a real phone.
- **What you play most** (`TopMusicView`): needs the `user-top-read` permission; an older sign-in is asked to connect
  again on that page only.
- **Change order** (`PlaylistOrder.swift`): nothing is sent until Save. Places are counted in the playlist's version
  (`snapshot_id`), and it refuses when Spotify hides some songs from apps, as their places are unknown.
- **App icons**: `tools/make-icons.py` makes them; the drawings are in `tools/icon_art.py`. All original: never copy a
  company's logo there. A new built-in theme needs an icon (`AppIcon.matching`, checked by a test).

## What people want: the first batch (owner asked for it, 23 Dec)

The ranked list for the app and for themes, its sources, the defaults picked
and what needs the owner's yes: `docs/dev/WHAT-PEOPLE-WANT.md`. Keep its
Status column right.

- `ListSort.swift`: the order of a playlist or Liked Songs, kept per list on
  the phone. What shows is what plays: every way to start a list goes through
  `ListSort`. `SortMemo` stops a redraw from sorting again.
- `Pins.swift`: pinned items first in Library, under Liked Songs.
- `ExplicitRule` (`QueueRules.swift`): filters what a tap starts and the pages
  that arrive later. `play(..., asIs: true)` is for music carried over from
  another device; without it the queued count would be wrong.
- Lists saved before explicit marks existed are read whole once
  (`TrackStore.marked`), up to 500 songs, to spare Spotify's budget.
- "Same volume for every song": `Engine.set_leveling`, librespot's Basic
  method. It only turns loud songs down. On by default, as in Spotify.
- `SleepFade`: the last 20 seconds before the sleep timer stops the music.
- `ThemeColors.swift`: colour sets for the editor's Start tray, and
  `color.ini` files. Data only, like `ThemeFile`: nothing is fetched or run.
- `PartSheet.swift`: Repeat a part. The jump back isn't told to other devices.
  `SongTrim` in the same file: Start and end. The end counts only as it is passed by playing (`passed`), so seeking beyond it plays on.
- `LyricsShare.swift`: up to five lines next to each other, as a picture.
- **Jumping back near a song's end.** The player reads about 10 seconds ahead,
  so by then the song is over for it and a plain seek does nothing. `seek`
  opens the song again there (`EndGuard.over`). Before, jumping back in the
  last 5 seconds, or twice to the same spot, could start the next song.

Settings since 23 Dec: Account first, then Appearance, Playback, sound and
storage. The day log, the reliability page and the engine are under
Settings > Developer; signing in and the library are under "Sign-in and
library". Older notes in this file name the old places.

## Themes closer to what they imitate (23 Dec)

`docs/dev/THEMES-COMPARED.md` has the side-by-side. New theme options:
tapToPlay, pillMini, songLengths, coverBars, outlineIcons (nil in an
upload-page theme made before them means yes, `ThemeSpec.filled`), stripes,
reflection, display, volumeBar, `chrome: handset`, `playButton: metal`. Pieces are in
`PlayerParts.swift`. Shuffle and repeat are in the queue on every theme.
`-demoArt` gives the demo a drawn cover, `-demoPlaying` makes it look playing.

## Themes lay out every page (owner, 23 Dec)

He found themes were only colour swaps outside Now Playing. `ScreenStyles.swift`
has the choices: home, library, rows, tabs, header, bar, headings, plus
`rowLines`. `ThemeSpec.pages` is the one table the editor, sharing and `filled`
use: add a choice there and as an enum, and it is saved, shared and tested.
The first case of each is the standard look (Midnight, Spotifast). The editor's
Pages tool sets them and shows the page each changes. `testPagesInEveryTheme`
takes a picture of every page in every theme.

App icons (owner, 23 Dec): only really good ones, 30 so far, and every one is the
Spotifast mark itself: the round button with the triangle, at the same size and
place, made of something else. No other subjects: a set of 55 drawn things and
an uneven cloud were dropped for that. Before adding or changing one, run
`tools/judge-icons.py`: two judges who don't know the names must both pass it
by the rules written there. He asked to stop adding once new ideas mostly fail:
the last batch lost four of nine (Pizza, Beach ball, Jupiter, Speaker), so it
stopped there. Ice, Lava and Marble failed too.

## Theme editor, round three (23 Dec)

**The new editor is off by default** (owner, 23 Dec): a theme or editor change that
scores 8.5 or less with the judges, or has no grades, stays off or optional. The
switch is at the foot of Themes (`newThemeEditor`); `ClassicThemeEditor` is build
189's editor. Tests of the new one launch with `-newThemeEditor YES`.

Three helpers with a part to play (artist, on the fence, first timer) grade the
editor from pictures: `tools/judge-editor.md` and `judge-editor.py` make their
kit, `docs/dev/THEME-EDITOR-GRADES.md` keeps the grades, what they said and the
fixes in order. Run them again after a change that people would notice.

- `PhotoMoods.swift`: a photo becomes finished themes (`PhotoMood`). Every mood
  sets the same options, so changing your mind leaves nothing behind.
- `CoverPlace`, `TitleSpot.onCover`, `TitleSide`: a cover made smaller and the
  title are dragged in the picture. One gesture on the whole canvas; a gesture
  on each part died whenever the parts were redrawn.
- `Theme.lightPlaying`: Now Playing in light colours, only for own light themes
  and never over a Canvas, a blurred cover or full-screen art. Everything on
  the player draws in `playerInk`, never `.white`.
- `View.titled` gives titles their own letters. Without its `.fontDesign(nil)`
  the app-wide design wins and every face looks the same.
- The editor ignores the keyboard, or its top bar slides off a small screen.
- `Theme.fadeTo` (a second background colour: whatever lies at the foot of the
  screen uses `theme.foot`), `Grain(wear:)`, `PlayButtonStyle.square`.
- **Layers** (`ThemeLayers.swift`, in the new editor only): up to 12 shapes, borders and words, each
  with a place, size, turn, strength and a colour, drawn as plain shapes (a big `Canvas` is cut off in the editor's small phone) behind the player, over
  it (never touchable, not over a Canvas video) or behind every page. Shared as plain values.
- Next: the artist's own letters.
- **A light and a dark look in one own theme** (`ThemeLooks.swift`): `ThemeSpec.other` holds the
  other look's five colours, everything else is shared. `turn()` swaps them, and is the only way to
  change `dark` on such a theme. `looks()` gives the app two themes with ids `<id>~dark` and
  `<id>~light` and the theme's id as their family; `ThemeSpec.kept` takes an id back to the theme's.
- **Text size** (`TextSize`) is iOS's own setting moved two steps, put on the windows
  (`TextSizer`), so sheets and top bars follow. Never on top of the very big accessibility sizes.

## Wi-Fi to cellular and back (from build 189's log, 24 Dec)

- A phone that changes networks keeps dead connections. `librespot_core::network`
  (`changed()`, called by `AppModel.watchNetwork` through `networkChanged()`)
  drops them; downloads and GET requests start again. Without that call a
  download gives up after 5, 10, then 20 s without data and asks again.
- Song data is passed on in 32 kB pieces, so what came before a break is kept.
- `LoadError::Network` is "couldn't be reached", never "not available". The
  stall watch loads the song again. A failed preload never touches the song
  that is playing.
- Quality steps down after two hold-ups within ten minutes, not one, and never
  for one within 30 s of a network change. Full quality returns after 5 minutes.
- Play/pause from outside the app counts once per 0.8 s (`OnePress`).
- A pause nobody asked for is undone once per 10 s (`OwnPause`).

## An iPhone has 1 MB of stack, a Simulator 8 (build 200, 24 Dec)

- Build 200 closed with SIGSEGV and an empty stack as Now Playing opened: the
  screen was one type nested so deep that Swift overflowed the main thread
  working it out. Every Simulator test passed. Build 189 passes the same tests
  with 1 MB, 200 fails each one that opens Now Playing.
- Parts of a big screen are `Boxed { … }` (Components.swift). Box new ones too.
- Full test runs use the optimised app with 768 KB of stack. Runs of named
  tests do with `-f phonelike=true`. Crash reports are kept with the pictures,
  and their crashing thread is printed in the log.
- Don't call a build ready before Now Playing has opened in a phone-like run.

## Save in's search box (24 Dec)

- On iOS 26 `.searchable` in the Save in sheet closed the app now and then
  (SIGABRT, unrecognized selector in `UIViewKeyframeAnimationState pop` from
  `_UISearchControllerInPlaceSearchBarAnimator`). It's `FindField` now; use
  that in sheets. Search, Library and playlists still use `.searchable`:
  `testSearchBoxesOpenAgainAndAgain` opens each six times.

## Lyrics in the Dynamic Island (24 Dec)

- A line is sent half a second early (`LyricsActivity.lead`), one update at a
  time, and again if iOS left it out. Words that didn't come are asked for
  again up to four times.
- iOS can quietly refuse a card's updates from an app that only plays music in
  the background (the log of `liveactivitiesd` says so; the Simulator never does
  it). Putting up a new card at every return to the app (build 204) was wrong: it
  froze the screen for 3 s and iOS refused it ("visibility"). A card is asked for
  only when there is none, off the main thread, and not again for 15 s after a
  no. `LyricsActivity` gives up on an update after 5 s, and the day log says 30 s
  after leaving, and on opening, whether iOS shows the newest line ("Lyrics
  card"). It worked on the Lock Screen and still stopped while another app was
  open, so a card takes its line down 5 s after the next is due (`lasts`), and
  `PlayerLine` (Settings, off by default) puts the line in Apple's own player,
  which iOS always updates: the owner confirmed on 207 that it stays in step with
  other apps open, where the card stood still again (38 sent, an old one shown).
  So `LyricsActivity.stopped` hands the line to Apple's player by itself, and
  anything new for the Island should be built on Apple's player, not the card.
  In CarPlay only with its own switch. No home screen widget shows lyrics.
- **Long lines in Apple's player** come in pieces of about 30 letters (`PlayerLine.pieces`): iOS's own
  scrolling can't be hurried. No source times single words, so a piece gets time by its length.
- **The album's place in Apple's player** (`PlayerLine.Below`): CarPlay's third line. The song's name
  by default, but only while the next lyric has the second line; another lyric or the album by choice.
- **"Spotify is holding this song back"** (owner, 212: seven skips in 4 s, then a 20 s start). Spotify
  refuses keys when asked for many. `audio_key.rs`: a song skipped past asks for no key (`SETTLE`),
  a key given is kept in memory until the app closes (`GIVEN`), an answer for a skipped song counts,
  and the wait after a refusal outlives a reconnect (`PACER`). Songs further on are fetched only once
  this one has 5 s of sound. Never ask sooner after a refusal: that makes Spotify hold back longer.
  On 214 it came right after opening too: the hold is the account's, not the connection's, and lasts
  28 to 40 s (measured in librespot PR 1844). So a refused key is asked for up to a minute (was 18 s,
  then a useless reconnect), and the songs after the next one get no key ahead (`PREFETCH_KEY_TRACKS` 0).
  Each start's line in the log ends with "N keys in 5 min, M refused with CODE".
- **Canvas on the Lock Screen** (`LockCanvas`, iOS 26, off by default): iOS takes 3:4 only, so
  a copy is cut from the Canvas and kept as `<id>.lock.mp4`. Whether cutting works with the
  app away is only known from a phone's log ("Lock Screen video"). On 212 the owner saw only
  the still cover. A first try that failed was never repeated, which is mended; Settings now
  says how it stands, and the log whether iOS came for the picture and the video.
  Reduce Motion, Low Power Mode and Auto-Play Animated Images off keep it still.
  `testTheCanvasIsOnTheLockScreen` locks the test phone (needs iOS 26), but the
  Simulator shows no player there: only a real phone tells whether iOS plays it.
  The owner's does since the retry (24 Dec): full screen on two songs, with lyrics and the next line.
- **Visualizers** (`Visualizer.swift`, `core/src/visual.rs`), off by default: the sound iOS takes is
  copied in the render callback only while one is on screen, read back as late as it's heard and
  at its speed. The equalizer and reverb come after and don't show. Settings goes before the
  theme's own; both editors offer them. None in the Island: iOS runs nothing of ours there.
- Apple's player (Lock Screen, Control Center, CarPlay, watch) is told everything
  again when the app is opened or left, and within a second when what it holds
  isn't what it was told. The Home Screen widgets show no song, only links.
- An iPad: `ThisDevice` names it (never write "iPhone" in a line), and a sheet
  full of rows takes `.roomySheet()`; its usual card ends above the foot, and a
  tap under it closes it.
- Questions (`asks`, never `confirmationDialog`): an iPad squashed the sheet of a
  whole page to a line at the top; there it's a box in the middle.

## Builds 218 to 222 (25 and 26 Dec)

- **Theme gallery** (`ThemeGallery.swift`, `Sources/gallery.json`; Themes, "More themes"): eight themes to
  look at and add. The page reads the list from `main` on GitHub when it opens, so a theme added to that
  file shows up without a new build; the copy in the app is used offline. Themes sent in come through the
  issue form (`.github/ISSUE_TEMPLATE/theme.yml`) and are read by hand. Not graded, so nothing in it is a
  default.
- **Crossfade** (`core/src/audio.rs`, `engine.rs`; off by default): not heard with real Spotify songs yet.
- **The new theme editor** is still off: the judges' best round averaged about 7.3, and it needs more than
  8.5. What they asked for next is in `THEME-EDITOR-GRADES.md`.
- **Menus and lost taps** (`SteadyMenus.swift`, 222): iOS 26 rebuilds an open menu once, 0.7 to 2 seconds
  after it opens. When the rebuild came just after the finger landed, the tap did nothing (about 1 in 25
  on the test phones). The rebuild is now skipped while a tap is under way. With the fix: 120 taps, none
  lost, five of them held. It isn't the app's own redraws: a menu that watches nothing did it as well.
  Only on iOS 26; it wasn't seen on iOS 18.
- **iPad**: its whole test group passed on 74b34b4 (before the gallery). Not called done until it passes on
  the newest build, two apps side by side are checked and someone tries a real one.

### Writing touch tests

- Scroll with `app.scrollOn(to:pages:)`. A row that only peeks in at the bottom counts as hittable, but the
  tap lands on iOS's home bar. Check what the mini player covers, too: things under it also count as hittable.
- Read many frames with `buttonFrames(startingWith:)`, one look at the page; asking one by one can time out.
- Don't assume where a song has got to: a slow test Mac may be 20 lines further on.
- To see what the app does during a rare failure, have a test branch write notes to a file in `/tmp`; an app
  in the Simulator can write there and the workflow can print it.

## The car: text that fits, and buttons that work every time (build 224)

- `CarText` makes every field iOS is told (title, artist, album; this phone's song and another
  device's) fit Settings → Car display (24 to begin with, 12 to 60, or 0 = don't shorten). iOS sends
  the same text to Bluetooth, CarPlay and the lock screen, so it counts there too.
- Lyrics are split by `PlayerLine.pieces`, however fast the line: what doesn't fit is never seen.
- Every outside button goes through `AppModel.press(_:)`, which tells the system the state it left.
  Add new ones there, with a test in `OutsideButtonTests` that presses it again and again.
- CarPlay's speed button looks the current speed up in `supportedPlaybackRates` by exact match and
  does nothing when it isn't there (read from iOS 26's own code). So speeds are told through
  `RemoteRules.told`, and the default rate is the speed chosen, as Apple's header asks.
- Not yet tried in a real car.

## A theme as a code to scan (build 227)

`Sources/ThemeCode.swift`. The code is a link, `spotifast-theme://add/…`, holding the theme's text squeezed with
zlib (about 400 characters). The iPhone's Camera opens it, so the app never asks for the camera. It is a scheme of
its own, the only one registered with iOS: a link from outside can't be one of the app's widget or sign-in links.
What comes in goes through `ThemeFile.read`, is shown, and is added only by a tap on Add. `ThemeArrival` shows it
on top of anything open and closes nothing, once the app is ready (a code can start the app).
In tests open links with `XCUIDevice.shared.system.open`: `XCUIApplication.open` never hands the link over. Past 1400 characters there is no code but a line that says so. Not in the theme editors: a
change there needs the judges first.

The car fixes of 224/225 and fast skips are confirmed by the owner on the real car and phone (27 Dec).

## Builds 245 to 247, and what is next (28 Dec)

- **Pages stop just past their end** (`ScrollEnds.swift`, 246). It watches every scroll view. Setting the offset from
  inside its own watcher must never be answered again: on Search the end moves as the field folds away, and the
  answers piled up until the app closed (246, seen on iOS 26 in the tests). 247 has the guard, and
  `ScrollEndsTests` recreates it. Stay off 246.
- **Equalizer**: 23 ready sounds, and the owner's own to save, rename, delete and undo (246). The sound playing and
  Save stay in sight under the bands (247).
- **One name per song for Apple's player** (246), so a lyric line in the title shouldn't make the Watch think the
  song changed. Not confirmed on a real Watch. The Watch's own Playing Next list is Apple's: no app can fill it.
  A Watch app of our own could; first find out whether one installs when signed with a free Apple ID.
- **The simple theme maker** (`ThemeMaker.swift`) is what the new editor opens with: one question at a time, all the
  tools behind a button. Behind the new editor's switch, which stays off until the judges pass it
  (`THEME-EDITOR-GRADES.md`). Not in 247.
- **"Themes freezes" was the test Macs**, not the app: a simulator just started keeps the whole Mac busy, and taps
  took a minute. `settle` in `ci-test.sh` waits for that first (3 minutes at most); after it, Themes opened in 1.2 to
  1.5 s twelve times of twelve. `ThemesOpenTests` keeps watch. The owner's phone logs show no freeze on a page.
- A run that says "cancelled" without a machine never ran. Run it again; it says nothing about the app.

## Build 248: what a side by side with Apple Music taught (29 Dec)

- **Compared from a screen recording, frame by frame.** The bar draws together on the way down and opens only at the
  top or by a tap on the tab. While small it keeps only play: Next and the device line left no room for the title.
  Title and artist go round together. All theme options, on in the gallery's **Moving glass**.
- **Built-in themes did not change.** Glass stays as it was until judges prefer the moving one (all three above 8.5).
  Five gallery themes show what the editor can swap: Moving glass, Tape deck, Pinned up, Still water, One hand.
- **The queue** has the position and back, play, next in every theme (`QueuePlayer`), or is part of Now Playing where a
  theme asks (`queueInside`). While songs are moved the buttons go away: on a small phone they left one song in view.
- **Repeat a part, Start and end** share one picker (`SpanPicker`): the song's shape, two handles, and the lyrics' lines.
- **Speeds in one tap** came and went again (249). When it will end is for podcasts (`SpeedFinish`, `PODCASTS.md`).
- **Credits** come from Spotify's own service (`core/src/engine.rs`, `SongCredits`).
- **Search** loads saved albums and followed artists itself; it used to find them only after Library had been opened.
- **The equalizer makes room** before it raises a band, so loud songs don't clip. Lossless is not possible: Spotify
  keeps it to its own apps.
- **`NowPlayingView` is built in steps** (`arranged`, `page`, `ground`, `pulledPage`, `body`). As one expression the
  compiler gave up. Add a sheet to `body`, a background to `ground`, and keep them apart.
- The volume slider's middle can only be judged on a real phone: a simulator doesn't draw it.
- In UI tests `isHittable` is true for a row that lies under the mini player. Scroll once first.

## Build 249: the queue and lyrics take the cover's place (29 Dec)

- **`QueueInside.swift`.** No page is laid over the player any more. The cover flies to a small place at the top, and
  the seek bar, buttons, volume and bottom row are the player's own and stay where they are. The same button closes it.
  Only for themes with `queueInside`; sideways and on wide screens the usual pages open.
- **History** is what really played on this phone (`HeardSongs`): kept on the phone only, 60 songs, never in the log.
  Skipped within five seconds isn't heard. Spotify's own list fills it once.
- **What stays at the top** follows from how far the list is scrolled and fixed row heights (`QueuePin`). Songs under
  it are masked away, not covered: no colour matches the cover's behind them. The list itself doesn't watch the
  scrolling, or a queue of thousands would be made anew at every step.
- **Fewer buttons**: no Edit, star or "…" on each row; Save queue and Clear upcoming are in the song's "…". In the calm
  player the speed stands small between the times. The speed page lost its row of ready speeds and the end time
  (podcasts only); handles show in Edit.

## Build 250: small fixes after 249

- **The handle closes the player itself while the queue is open** (`HandlePull`): iOS's own pull was switched off there,
  so that scrolling the queue back up doesn't close the player.
- **Lyrics in the player** start right under the song (`LyricsBody` `anchor`).
- **Page ends**: a page whose big title folds as it is held at its end is held once more (Search).
- **Swiping between songs** (`TitleSlide.swift`): the names follow the finger, the next song's beside them, the song
  changes when they land; in every theme on the names and the small player. In the calm player a swipe on the cover
  moves the names too and the cover stands still (Apple's, from the owner's recording). A swipe back always goes to
  the song it showed (`previous(always:)`); the button still starts the song over first.
- **A song's pages** (album, artists, E): the core's `.track` event carries them, so a song another device handed over
  has Go to album too (`described`, `fillQueue`).
- **The speed bubble** has Reverb, Karaoke and More on top, the six speeds, and your presets with a plus below.
- **Karaoke** (called Sing until 29 Dec, and still in the code: `Sing.swift`, `VoiceCut.swift`, `AudioOut.cutVoice`): iOS's AUSoundIsolation with a mix below 0 takes the
  voice away. It is in the sound's way only while on, before the speed. Alone it buzzes and pumps (what is left of the
  voice goes 10 dB up and down): `core/src/sing.rs` lays a quiet, steady copy of the voice under it (song less iOS's
  rest), 2 to 3 times steadier, with the music a little fuller. Until build 258 that copy was only dull, which the owner heard as
  "muffled through a door"; since then it has no body (under 430 Hz), a little lift round 1.5 kHz and mostly comes from a small room. The slider is its `level`; at 1 the song
  is itself. Turning places down by a mask (Wiener) was tried: no buzz, but the music pumped. Late by iOS's 76 ms (finer
  model, iOS 26: 133 ms), which `heardNow` and the visualizers take off. Measured by `tools/probe/sing.swift` on the
  branch `sing-probe`. Not told apart well: steady synths, which lose a little. Since 30 Dec that filter is only the backup, and what is heard in the
  first moment: **the song remover** (`SongCut.swift`, `core/src/remover.rs`) is a Core ML model for songs (UVR-MDX-NET Voc FT, MIT,
  32 MB, fetched by `tools/get-voice-model.sh`, n_fft 7680 whatever its page says). On `sing-probe` it was 10 dB nearer the right
  music than iOS's, with 0.25 s of what follows. It works on the ten seconds waiting in the ring, so nothing is heard later;
  after a skip the voice is there until the first piece is done. Never on the graphics chip (iOS forbids it with the phone locked).
  Three pieces slower than 1.3 s, and iOS's filter takes over. The owner wants the app with and without it as two files, on final builds only.
- **Lyrics in the player**: other lines out of focus; looking around in them, the controls step back.
- **Artist page with the name in the middle** (`artistMiddle`; unset, it follows `queueInside`).
- **Long titles** (`Marquee`): title and artist set off together (`LapsTogether`), the left fade comes and goes softly,
  and they start again after another page covered them. `SongLine` is a title or artist that goes round where the theme
  says so: small player, Now Playing, the queue and lyrics in it, the lyrics page and over a Canvas.
- **On its side** (`Turning.swift`, `NowPlayingView.sidePage`): an iPhone turns only while Now Playing is open; Info.plist
  stays upright and the app delegate's mask says otherwise. One page for every theme: cover (or Canvas) left, column right
  with the controls, the queue (`InsideList`) or the words (`InsideLyrics`) in its middle (`QueueParts.alone`). Theme art
  set out for an upright page (stickers, letters) stays off it. Not an iPad or an unfolded phone (`SidePlaces.fits`).
  No Autoplay pill: Spotify doesn't give apps similar songs.
- **Speed** (`SpeedBubble.swift`): every speed number opens a bubble (`SpeedOpener`), not the page; More has the page. Six
  speeds, a dial on a swipe, + puts the speed in the place of one of the six (1× stays; songs and talk apart, `speedSpots`).
  `SpeedLook` gives it the theme's colours, button shape and a dial like its position bar. Tests go in by `app.openSpeed()`.
- **When nobody sings** (`BetweenLines.swift`, Settings, under Lyrics in Apple's player; the song's name by itself): in a
  break of 5 s or more, or a song without words, the title there is the playlist, a cheer, dancing emoji (a step a
  second, not on the beat: iOS isn't told faster) or your own words. Never in a car.
- **Plays aren't reported to Spotify** (librespot never has): Recently played there and Wrapped don't know of them.
  Settings > Developer > "Tell Spotify what you play" (`tellPlays`, OFF, must stay off by default) tries to:
  `listening.rs` in librespot's core and playback, from its withdrawn pull request 1759. One report a play, when it
  ends, with the time really heard: sound thrown away by a skip or seek is taken off, a faster song counts for less,
  the same song loaded again further on is one play, under a second is none. Private messages of Spotify's, so the
  account is at risk; whether it counts for Wrapped isn't known. The log has a line for every play sent and
  Spotify's answer (`plays_notes`), never which song. Accepted isn't the same as counted: on 29 Dec plays
  were accepted and not in Recently played. That test was a minute of skips, and Spotify lists only what was
  heard for over 30 s, so it proves nothing yet: the app now looks itself (`lookForPlay`), 3 and 15 minutes after. A play cut off by closing the app isn't told.
  Home mixes in what played here (`HeardSongs.mixed`).

- The car's speed button goes round the presets in the speed bubble and nothing else (owner, 30 Dec): `RemoteRules.row` and `pick`. The car knows only speeds, so reverb and two presets of one speed are worked out here.

**Closing Now Playing by a pull.** In themes with "Player grows open" iOS closes
the page itself, but only for a slow, long pull: a flick is left alone (seen in
tests on iOS 18 and 26, and by the owner on 27). `leftByIOS` in NowPlayingView
closes it then, unless iOS is moving the page already (`PlayerPage.moving`).
`PullTests` flicks and pulls in every theme and after everything else done there.
A drag iOS takes over never gets its `onEnded`: reset what it held with a
`@GestureState` as well.
