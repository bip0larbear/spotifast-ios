# Brief for the next session: make Spotifast a real iPhone app

the owner has phase 2 working: sign-in from the PC (kept in the Keychain), playback,
lock screen title/artist/cover/time, the app icon. It still feels like a bare
prototype; he wants a real app with real app features.

## Read first
- The plan: `the Spotifast PC folder\contrib\remote\IOS_APP_PLAN.md`,
  all of it: quiz answers, phases, "Decided", "Decisions made while you were away".
- Spotifast PC source for library, search, lyrics and speed logic:
  `the Spotifast PC folder\src`.

## Do
1. The plan's design mockup step first, before the library screens: Apple Music
   style, theme tinted by album art, Home / Search / Library tabs, mini player
   bar, Now Playing with the cover plus lyrics, a speed slider with presets and a
   reverb toggle. Get the owner's OK on the look.
2. Then phase by phase: library (Liked Songs first, recently played), search
   with result tabs, queue (simple drag, smart shuffle, real Next/Previous on the
   lock screen), speed (pitch moves with speed, per song, never resets),
   lyrics, then the rest of the plan.
3. Each phase ends with a green build and short install/try steps for the owner.

## How builds work
- Push to `main` (approved for this repo) runs the macOS build that makes the
  `Spotifast-ipa` artifact; the owner installs it with Sideloadly (free Apple ID).
- A build is about 2 macOS minutes of roughly 200 a month: test locally first
  (`cd core; cargo test --lib`), check generated Swift names with
  `core/bindgen`, batch changes.
- Siri's second name is "Spotifast" (commit cf0b963, not pushed yet; it goes
  out with the next build).

## Keep (hard-won fixes)
- librespot is vendored in `core/vendor/librespot`. Its one change: on iPhone
  it signs in as a Mac (Spotify answers the iPhone label with "Try another
  access point").
- webpki TLS roots (native roots find nothing on iOS); the session is created
  inside the engine's tokio runtime; release keeps panic=unwind.
- `real_sign_in` (ignored test in `core/src/engine.rs`) signs in for real from
  a pairing JSON in SPOTIFAST_PAIR_FILE. A one-time pairing: POST
  `/api/pair/open`, then GET `/api/pair` on 127.0.0.1:47850 with the page key.
  Loopback testing only; never log the key or the credentials; delete the
  JSON afterwards.

## Working with the owner
Beginner: short steps. Send design questions as notifications; after about
5 minutes with no answer, pick what fits the quiz and the plan, write it in
the plan's "Decisions made while you were away" list, and stop only for
things only he can do.
