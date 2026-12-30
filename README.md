# Spotifast for iPhone

**A personal iPhone build of [Spotifast](https://github.com/crmne/spotifast),
made mainly for changing playback speed on iPhone** (slowed, sped up, with
reverb and EQ, saved as presets). It's shared as-is in case it's useful.

**Looking for Spotifast on your phone?** The mobile version of Spotifast is
[**Spotifast Mobile**](https://github.com/batatinhafcbatatinha-pixel/spotifast-mobile),
an Android port of the desktop app. This repo is the separate iPhone build.

What this one is: an unofficial iPhone music player for Spotify with
**playback speed, reverb and an equalizer** built in: any speed from 0.25× to
2×, saved as your own presets. It's a companion to the Spotifast desktop app,
and plays through [librespot](https://github.com/librespot-org/librespot)
instead of the Spotify app.

> **Not affiliated with Spotify.** "Spotify" is a trademark of Spotify AB. This
> is a hobby project; Spotify may change things that break it at any time.

## What it does

- Home, Search and Your Library, with playlists, albums and artists
- Now Playing with lyrics, queue, AirPlay/Bluetooth device, like and share
- Speed (0.25×–2×), reverb and a 10-band equalizer; save your own presets;
  hold Next / Previous (headphones, car, lock screen) to step through presets
- Swipe a song right to queue it, left to like it
- Siri and Shortcuts: play/pause, skip, speed, reverb, presets, queue a song
- Lock screen and Control Center controls; several colour themes

## What you need

- **Spotify Premium** (librespot can only play with Premium)
- **An iPhone on iOS 17 or later**
- **A Windows or Mac computer** with [Sideloadly](https://sideloadly.io) to
  install the app, and a free Apple ID
- **Spotifast on your computer**, once, to pair the phone (it hands the phone
  a sign-in for playback)
- **Your own Spotify developer app** (free, at developer.spotify.com) for the
  library and search; the app shows the redirect URI to add

## Install

1. Open **Actions → Build** on this repo, pick the newest green run and
   download **Spotifast-ipa** (you need to be signed in to GitHub). Unzip it to
   get `Spotifast.ipa`. (Want Home Screen widgets? Take
   **Spotifast-with-widgets-ipa** instead. It is the same app, but uses two of
   the ten App IDs a free Apple ID gets each week.)
2. Plug in the iPhone, open **Sideloadly**, drag `Spotifast.ipa` in, enter
   your Apple ID and press **Start**.
3. First time only, on the iPhone: **Settings → General → VPN & Device
   Management →** your Apple ID **→ Trust**, then **Settings → Privacy &
   Security → Developer Mode** on (the phone restarts).
4. Open the app, then **Settings**: paste your Spotify client ID, and pair
   with Spotifast on the computer.

With a free Apple ID the app stops opening after 7 days; install it again with
Sideloadly to reset the clock (your settings stay).

## A note on this repo's history

This started as a private repo and went public later, because private builds
on GitHub's Mac machines cost money and free ones don't (short version: broke).
Older commits come from the private days, so some of the earlier code and
notes may look rough, unfinished or written for one person.

## Picking up development

Start with **[docs/DEVELOPING.md](docs/DEVELOPING.md)**: how it is built, how
the GitHub builds and simulator tests work, and where everything lives.
Working notes from building it so far are in [`docs/dev/`](docs/dev/).

## Licence

Karaoke takes the voice out with UVR-MDX-NET Voc FT, by Kimberley Jensen for
Ultimate Vocal Remover, in [gyoom's version for iPhones](https://huggingface.co/gyoom/UVR-MDX-CoreML) (MIT).

The photo themes use photos from [Unsplash](https://unsplash.com/license), credited in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

MIT, see [LICENSE](LICENSE). It builds on Spotifast and librespot, both MIT;
their notices are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
