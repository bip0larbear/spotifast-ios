# Plan: Spotifast on the iPhone

Status: plan only, nothing built beyond the phase 0 Siri test app.

This replaces the earlier plan for a phone player for the PC stream. That plan
is kept in `IOS_REMOTE_PLAYER_PLAN_old.md`. It needed the PC on and streamed
live from home. This one is Spotifast itself on the phone: it talks to
Spotify directly, with no PC, no Tailscale and no live stream to drop in dead
zones.

The Spotify app stays installed, hidden. You go back to it for songs you
downloaded there, because iOS locks those inside Spotify's app.

## What 1.0 does

1. **Car basics:**
   - play, pause, skip, seek
   - resumes after calls and Siri at the exact spot
   - lock screen, Control Center, CarPlay Now Playing and steering-wheel buttons
   - hands-free Siri commands for speed, play, pause and skip
   - preloads as much as it can, at the highest quality on cellular and Wi-Fi
2. **Library:**
   - search, with results in tabs
   - playlists, with songs added and removed
   - Liked Songs at the top, albums
   - a queue you drag to reorder
   - smarter shuffle
   - synced lyrics
   - shows up as a speaker in the Spotify app (Spotify Connect)
3. **Spotifast extras:**
   - a speed slider and presets, including ones you save
   - pitch that moves with speed
   - a reverb toggle for slowed + reverb
   - speed remembered per song
   - speed kept in sync with the PC Spotifast and SpotiPad (see below)
4. **Switchable themes:** the Spotify-style look plus looks inspired by other players (see below)

Later (not 1.0):
- saving favorites for offline
- radio, friends and new releases
- a CarPlay icon, which needs a paid account

## Your answers (design quiz, 19 Dec 2026)

| Area | Choice |
| --- | --- |
| Style | Like Apple Music. Theme tinted by album art |
| Tabs | Home / Search / Library. Home shows your playlists. Mini player bar above the tabs |
| Now Playing | Cover plus lyrics. Swipe the cover to skip. Haptics off |
| Icon | The Spotifast logo |
| Speed | Slider and presets, with custom presets you save. Pitch moves with speed (nightcore / slowed) |
| Reverb | A toggle inside the speed slider, for slowed + reverb |
| Speed memory | Remembered per song, never resets: a song you set keeps its speed, and any other song plays at the last speed you used |
| Siri | Speed plus play, pause and skip. Phrases start with "Spotifast" |
| CarPlay | The Now Playing screen (free) |
| After a call or Siri | Resume at the exact spot |
| Preloading | As much as it can |
| Quality | Highest (320 kbps) on cellular and Wi-Fi, about 150 MB an hour |
| Library | Sorted by recently played. Liked Songs at the top |
| Search | Tabs for songs, albums, artists and playlists |
| Queue | A simple list you drag to reorder |
| Shuffle | Smarter: spreads out songs by the same artist |
| Lyrics | Day one |
| Playlists | Add and remove songs |
| Spotify Connect | Yes |
| Sign-in | Whatever's simplest, so pairing from the PC |
| Account | Your own Premium. A free Apple ID to start |
| First build | Playback works, rough UI. The final UI must still be really good and phone-first |
| Offline | Spotifast saves favorites later (see "Your Spotify app cache" below) |

How the less obvious ones are built:
- **Reverb:** an AVAudioUnitReverb after the speed unit, switched by the toggle
  in the speed panel. A built-in "Slowed + reverb" preset sets 0.85x with
  reverb on.
- **Preloading:** librespot keeps songs in a disk cache on the phone. While
  one song plays, the app fetches the next songs in the queue in full, as far
  as a size limit you set (default 2 GB). A dead zone then only matters if it
  outlasts everything already fetched. This cache is also the start of
  offline favorites later.
- **Lyrics:** Spotifast's `lyrics.rs` comes over unchanged. It uses no other
  part of the desktop app. It tries Spotify's synced lyrics first, then
  LRCLIB. They scroll in time on Now Playing.
- **Spotify Connect:** Spotifast's player already runs it (librespot-connect).
  One iPhone limit: the phone shows up in the Spotify app only while
  Spotifast is open or playing. iOS suspends idle apps, which then drop off
  the list.
- **Smarter shuffle:** the core builds the shuffled order itself and keeps
  the same artist apart where it can.
- **Recently played sort:** Spotify's recently-played list combined with the
  app's own play history.

## Your Spotify app cache

**Don't delete it yet.** It doesn't affect Spotifast: the two caches are
separate. Spotifast can't use Spotify's downloads, and deleting them doesn't
help Spotifast's cache grow. The only reason to delete it is phone storage.

You'll be told when it's safe: once offline favorites work, and you've played
them with the phone in airplane mode. Until then, Spotify's downloads are
your only offline music.

## Answer: yes, a SwiftUI app with a Rust core

The work splits like this:

| Part | Rust (reused from Spotifast) | Swift (new, iPhone-native) |
| --- | --- | --- |
| Spotify session, login exchange, reusable credential | librespot (Spotifast's fork, same revision) + `auth.rs` | Keychain storage, the sign-in screen |
| Finding, decrypting and decoding songs | librespot player. It fetches the current song and the start of the next, so a dead zone of up to a song's length is not heard | |
| Queue, shuffle, repeat, next/previous | librespot player and Spotifast's `player.rs` logic | |
| Library and search reads | `session_reads.rs` (Spotify's own client protocol, no rate limit) and `api/` for the rest | Turning results into screens |
| Audio output | A small sink that hands PCM to Swift through a lock-free ring buffer | AVAudioEngine: an AVAudioSourceNode reads the ring |
| Speed and pitch | | Apple's AVAudioUnitVarispeed (record-style: faster is higher, as Spotifast does today) and AVAudioUnitTimePitch (speed without pitch change, or a pitch shift on its own) |
| Audio session, interruptions | | AVAudioSession `.playback`, background audio. After a call or Siri it resumes where it stopped |
| Lock screen, CarPlay Now Playing, wheel buttons | | MPNowPlayingInfoCenter, MPRemoteCommandCenter |
| Siri | | App Intents + App Shortcuts. They run in the background, speak a reply and never open the app |
| UI | | SwiftUI, designed for the phone |

Why this split:
- Rust keeps the hard Spotify parts that already work in Spotifast.
- Swift does everything Apple only offers in Swift, and Apple's speed and pitch
  units are better and cheaper than porting Spotifast's resampler.
- Position stays exact: Swift counts the samples it actually played and
  reports that number, scaled by the speed.

**The bridge:** [UniFFI](https://mozilla.github.io/uniffi-rs/) (Mozilla's, used
in Firefox for iOS).
- It generates the Swift API from Rust and supports `async` and callbacks for
  player events.
- The Rust crate builds for `aarch64-apple-ios` and is packed into an
  XCFramework that the app links.

**Reusing the code:**
- A new crate, `core/`, in the `spotifast-ios` repo copies the parts of
  Spotifast that don't touch the desktop UI:
  - `auth.rs`, `credentials.rs` (Keychain store only), `api/` and
    `session_reads.rs`
  - the queue parts of `player.rs` and `backend.rs`
  - `speed.rs`
- I checked: none of these use egui. `backend.rs` and `model.rs` do, so only
  pieces of them are taken.
- The desktop-only parts are left out: fastframe audio, the tray, MilkDrop,
  Winamp skins, Soloist and Cast.

## Signing in (biggest risk 1)

Spotifast's PC sign-in uses two grants:
- **Playback:** Spotify's desktop identity, through the browser and back to
  `127.0.0.1:8898`. It's exchanged for a reusable credential.
- **Library and search:** your own Spotify developer app's client ID, through
  `127.0.0.1:8989`.

Two ways to do this on the phone:

| | A. Pair from the PC (recommended first) | B. Sign in on the phone |
| --- | --- | --- |
| How | Your Spotifast page gets a "Set up iPhone" button. The phone app opens it over Tailscale once and receives the playback credential and your developer app's grant. | An in-app web sheet opens Spotify's sign-in, and the app catches the `127.0.0.1` redirect. |
| Risk | Low. It reuses what already works on the PC. | Medium. Google, Apple and Facebook sign-in often refuse in-app web sheets. Spotify may treat the desktop identity differently on a phone. |
| After setup | The PC isn't needed again unless Spotify signs the phone out | No PC at all |

The plan is A for the first builds and B later as a backup. The credential
travels once, on your own Tailscale network, to your own phone, behind the
page key. It's stored only in the iPhone Keychain.

## Building on Windows (biggest risk 2)

GitHub's Mac runners build it, as with the Siri test app. That workflow
already works: the test app built in 18 seconds.

New for the Rust core:
1. `rustup target add aarch64-apple-ios`, then `cargo build --release` for the
   core.
2. `uniffi-bindgen` generates the Swift file, and `xcodebuild
   -create-xcframework` packs the library.
3. XcodeGen, an unsigned archive, and the `.ipa` as now.
4. Rust-cache saves compiled dependencies between runs. The first build is
   about 15–20 minutes and later ones about 5–8.

Things that could break the first Rust build:
- TLS roots: rustls native roots on iOS. If they fail, it switches to bundled
  roots.
- `ring` cross-compiling.
- librespot features meant for desktops. It's built with no audio backends,
  since Swift plays the sound.

Phase 1 exists to flush these out before any feature work.

**Build minutes:** on a private repo, Mac minutes count 10x against the free
2,000, which is about 200 Mac minutes a month. With Rust that's only about
15–25 builds a month. Options:
- make the repo public: unlimited free builds, and the code holds no keys or
  personal data
- keep it private and build less often
- pay for minutes

## Background audio (biggest risk 3)

- While music plays, iOS keeps the app running when locked or in CarPlay.
- During a long pause, iOS may suspend the app and Spotify's connection drops.
  Spotifast's librespot fork already reconnects and resumes after a dropped
  session (librespot PR #1765). The app reconnects when you press play.
- On a call or Siri, Swift saves the exact position and pauses. When iOS says
  the call is over, it resumes. If the session dropped meanwhile, it reloads
  the song at that second.
- Wi-Fi to cellular switches: NWPathMonitor notices and the session
  reconnects. The song already fetched keeps playing meanwhile.

## The UI, designed for the phone

Apple Music style, tinted by the playing song's cover, with speed as a
first-class control. Nothing desktop carries over.

- **Tabs at the bottom:** Home (your playlists), Search, Library. The mini
  player sits above the tabs.
- **Now Playing:**
  - opens full-screen from the mini player and swipes down to close
  - cover with synced lyrics below it, and a background tinted from the cover
  - swipe the cover left or right to skip
  - scrubber with times, and big play, pause, skip and back buttons
  - a speed chip ("1.00x") opens the speed panel:
    - the slider (0.5–2.0)
    - presets: Slowed 0.85, Normal, Sped up 1.25, Slowed + reverb, and your
      own, saved with "+"
    - the reverb toggle
  - pitch moves with speed
  - a queue button
- **Queue:** a plain list you drag to reorder and swipe to remove. "Play next"
  and "Add to queue" from any song's long-press menu.
- **Library:** Liked Songs at the top, then playlists and albums, sorted by
  recently played. Add to and remove from your playlists.
- **Search:** results as you type, in tabs for songs, albums, artists and
  playlists.
- **Feel:** no haptics, Dynamic Type, VoiceOver labels, the Spotifast logo as
  the icon.

The UI is designed in the browser first as a clickable mockup. You approve it
before it's built in SwiftUI.

## Siri, hands-free

App Shortcuts, ready as soon as the app is installed, with nothing to set up:
- "Spotifast slower", "Spotifast faster", "Spotifast normal"
- "Spotifast slowed", "Spotifast sped up"
- "Spotifast speed 1.25", from a fixed list: 0.5, 0.75, 0.8, 0.85, 0.9, 1,
  1.1, 1.25, 1.5, 2
- "What speed is Spotifast"
- "Spotifast pause", "Spotifast play", "Spotifast skip", "Spotifast back"

Each replies in one spoken line. The wheel buttons and plain "Hey Siri,
pause" also work, through Now Playing.

## Speed sync with your other Spotifast clients

You want the phone, the PC Spotifast and SpotiPad (the desk controller with
the rotary knob) to share one speed. The phone plays on its own, so the PC is
not in the sound path. Sync is a small extra on top, and it only runs when the
phone can reach the PC.

**How it works: the PC is the hub.**

- The PC Spotifast already keeps one speed number and already accepts changes
  from two places: the phone remote page (`/api/speed/get`, `/set`, `/up`,
  `/down`, over Tailscale with your key) and SpotiPad's local interface
  (`GET` and `POST /speed` on the PC itself). The knob keeps working as it
  does now. Nothing changes on SpotiPad.
- **Phone to PC:** when you change the speed on the phone, the app calls
  `/api/speed/set` on the PC. The PC and SpotiPad follow.
- **PC to phone:** while a song plays, the app asks `/api/speed/get` every
  2 seconds. When the number differs from what the phone last knew, the phone
  switches to it, the same way a slider drag does. A turn of the knob shows up
  on the phone within about 2 seconds.
- **The PC address and key come from the set-up link** you already use to sign
  the phone in (`http://<pc>:47850/api/pair?key=...`). The app keeps them in the
  Keychain next to the sign-in, so there is nothing extra to enter.
- **Needs Tailscale on the iPhone** and the PC on. Without that the phone just
  plays alone at its own speed, no errors.
- **Settings has a "Sync speed with my PC" switch**, on by default once the
  link has been used.

**Rules that keep them from fighting:**

- The newest change wins. The phone ignores the PC value it just sent.
- Per-song memory stays on each device. Sync shares the speed now. When the
  phone starts a song it has a saved speed for, it applies that and shares it,
  so the knob shows what you hear.
- Back in range after being alone: while the phone is playing, its speed wins;
  while it is paused, it takes the PC's.
- Reverb stays on the phone for now. The PC only has a speed number.
- iOS only lets the app poll while it is playing (the audio keeps it awake).
  Paused and in the background, nothing syncs until you open the app.

**Later, optional:** a "wait for a change" request on the PC side, so changes
arrive at once instead of within 2 seconds. That is a small change to
`src/remote.rs` in the PC repo, and I'll only do it when you say so. The
build is phase 6, with the speed panel.

## Themes

You are tired of the Spotify look and want to switch looks, like old and
other players. The plan:

- A theme is colors, type sizes, row style and a few layout choices (how Now
  Playing and the mini player are laid out). The app's screens read all of
  that from one theme, so adding a look is one new file, not a new app.
- **Spotify-style stays as one theme**, and is the first one built.
- The others are looks **inspired by** SoundCloud, iTunes and Windows Media
  Player, with no logos, names or icons from those products.
- **Spotifast desktop-style:** the PC app's own look: blue-black surfaces
  (`#0f1114`, `#15181c`, `#1d2127`), green accent `#1ed760`, Inter type, the
  "Good evening" Home, pill chips, the queue as its own page, and the green
  spectrum behind the player bar and mini player. Mockup in
  `docs/mockup-themes.html`. Two things it needs that the other themes don't:
  bundle the Inter font (free, open license), and a small tap on the engine's
  sound output to draw the spectrum (the PC app does this already; on the
  phone it is extra work in phase 6).
- **More looks the owner asked for (19 Dec), in `docs/mockup-themes-2.html`:**
  - an iPod-era click-wheel player: a small LCD with a list or Now Playing,
    and an on-screen wheel that scrubs and skips
  - a fashion look: a white-on-black photocopy look, and a red-and-black
    version with rhinestone dots, silver stars and chain, and a red gem
    play button
  - an Pixel RPG-style look and a Lab readout-style look, as looks inspired by
    the games, with no logos or art from them
  - These were drawn from memory and from a short description of his
    reference photos, so photos or reference images
    and the games would make them closer.
- **Cover colors depend on the theme.** Modern themes (Spotify-style,
  Spotifast desktop-style) take their colors from the album cover. Older or
  fixed-look themes (iPod, photocopy, red and black, Pixel RPG,
  Lab readout) keep their own colors. Each theme says which it does.
- **Themes never switch on their own, and the phone keeps its own choice.**
  the owner picks, Day or Night included. No automatic day/night or car/gym
  switching, and the phone does not
  follow the PC or SpotiPad theme.
- **cozy pastel-style** ("COZY"): a cozy pastel look with rounded shapes,
  a friendly greeting, rooms for playlists and the lyric as a speech bubble.
  A look inspired by the game, with no logos or art from it.
- **Day and night versions.** Themes that have both in their real counterpart
  offer both in Settings > Appearance, with a Day / Night switch on the theme:
  SoundCloud-style and iTunes-style (night versions mocked up), and
  Spotifast desktop-style (the PC app already has a light palette). The
  dark-only looks stay dark.
- **Settings > Appearance** lists the themes with a small preview of each. The
  choice is kept on the phone. Music, queue and speed behave the same in every
  theme.
- Mockup: `docs/mockup-themes.html` (the switcher plus Home and Now Playing in
  three themes). the owner's OK first, then the theme system goes into phase 5.

## Phases (each one a build you install and test)

| # | What | Done when |
| --- | --- | --- |
| 0 | Siri test app (**built, ready to install**) | "Hey Siri, Spotifast hello" answers while driving |
| 1 | Rust core builds for iOS in GitHub, linked through UniFFI | The app shows a line that came from Rust |
| 2 | Pairing from the PC, then play a song by link through AVAudioEngine at 320 kbps, locked, with a rough UI | A song plays with the phone locked (your "first build" goal) |
| 3 | Car basics: queue, next/previous, seek, interruptions, Now Playing, disk cache and preloading, reconnects | 30 minutes of driving with no gaps, and calls resume at the exact spot |
| 4 | Siri: speed, play, pause, skip | All of them work hands-free in CarPlay |
| 5 | UI mockup for your approval, then the theme system (Spotify-style first), Home, Library, Search, Queue, Now Playing with lyrics, editing playlists, smarter shuffle | You can do everything without the Spotify app |
| 6 | Speed panel: slider, presets you save, reverb, per-song memory; speed sync with the PC; the other themes; Spotify Connect; the icon; polish | 1.0 |
| 7 (later) | Offline favorites (then your Spotify cache can go), sign-in on the phone, radio, optional paid extras | |

**Why not everything in one build?** A first build that only proves Rust
compiles for iOS can fail in one place that's easy to find. A first build with
everything can fail in twenty places at once.

## Free Apple ID vs $99

The same as the earlier plan:
- **Free:** everything above works, but the app stops opening after 7 days.
  Install again with Sideloadly, or use its auto-refresh with the PC on.
- **$99/year:** lasts a year, can install from TestFlight over the air, and
  lets you ask Apple for a CarPlay icon.
- **Start free.**

## Decided (19 Dec 2026)

- **Sign-in:** pairing from the PC first.
- **Spotify login:** email and password. That's the easy case for signing in
  on the phone later: no Google, Apple or Facebook page that refuses in-app
  web sheets.
- **Repo:** `spotifast-ios` stays private. That allows about 15–25 Rust
  builds a month on the free minutes, so:
  - Rust-cache on every run.
  - Builds run only when the app's code changes (paths filter), not for
    edits to the docs.
  - Several fixes are batched into one push.
  - The Actions usage page is checked before a run of many builds.
- **Pitch:** moves with speed.

## Progress

| Phase | State |
| --- | --- |
| 0 Siri test | Built. Siri heard "Spotifast" as Spotify; second name "Spotifast" added (goes out with the next build), not yet confirmed in the car |
| 1 Rust engine on iPhone | **Passed** on GitHub (19 Dec): librespot builds for iOS, the bridge works, about 2 minutes a build |
| 2 Sign in from the PC, play a song locked | **Passed on the phone** (19 Dec): signs in, plays, lock screen shows title/artist/cover/time, sign-in kept in the Keychain, app icon |
| Next | the owner asked for the real app UI next ("make it app like"): mockup first (phase 5), together with the phase 3 queue. See `C:\dev\spotifast-ios\HANDOFF.md` |

## Decisions made while you were away

- **Siri second name "Spotifast"** (was "Speedy"; changed to a private name,: Siri hears "Spotifast" as Spotify and opens
  Spotify. The app now also answers to "Spotifast" ("Hey Siri, Spotifast hello"),
  and tells Siri "Spotifast" is said "Spoti Fast". Every later Siri command
  (speed, play, skip) works with either name. Easy to rename if you prefer
  another word.
- **Sign-in identity:** on iPhone the engine signs in to Spotify as a Mac;
  Spotify turns the iPhone label away for the sign-in handed over from the PC.
- **Sign-in kept in the Keychain:** survives reinstalling with Sideloadly,
  so the set-up link is needed only once.
- **Lock screen until the queue exists:** title, artist, cover, time and
  dragging the bar work; Back restarts the song; Next stays greyed out until
  phase 3 adds the queue.
- **App icon:** the Spotifast logo (green play button) on a dark background.

- **Set-up link:** "Set up iPhone app" on your Spotifast page opens a
  hand-over that lasts 2 minutes and works once. The app then keeps the
  sign-in, so it's needed again only if Spotify signs the phone out.
- **Where the sign-in is kept:** librespot's cache in the app's folder, plus
  the iPhone Keychain (done early, in phase 2, so reinstalls keep it).
- **Spotify identity:** the phone signs in as Spotify's desktop client, the
  same one as the PC sign-in it was handed, and says it is a Mac (Spotify
  refuses the iPhone label for that sign-in).
- **Song cache:** 2 GB, in the app's folder, and kept out of iCloud backups.
- **Sound path:** the engine decodes about 2 seconds ahead into a buffer
  that iOS reads. A skip or seek throws that buffer away, so changes are
  heard at once.
- **Calls and Siri:** a basic resume came along in phase 2: playback pauses
  when a call or Siri starts and resumes when iOS says it may. Phase 3 makes
  it resume at the exact second, even after the connection drops.
