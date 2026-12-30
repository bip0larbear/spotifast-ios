# Podcasts: the player to aim for

Notes from a look at Apple's podcast player (29 Dec), for roadmap item 8
(HANDOFF.md, "6a"). Its behaviour, in our themes' own look: no copied names,
pictures or icons. Not built yet unless it says so.

| Part | What it does | Ours |
|---|---|---|
| Player | Large art, release date over the episode's name, show under it | To build |
| Buttons | Speed, back 15 s, play, ahead 30 s, sleep timer in one row | To build; the sleep timer exists in the "…" menu |
| Timeline | Split at the chapters; the right side is the time of day it ends at this speed | To build; the end time is in the speed sheet (songs too) |
| Speed | Usual speeds in one tap, then a ruler from slow to fast | Built for songs: one-tap speeds, slider, end time. "Clearer voices" to look into (our equalizer has a voice sound) |
| Transcript | Follows the voice, the sentence now is bright, words light up | Only if Spotify gives us the transcript: check first |
| Chapters | The chapter's name over the transcript opens a list with lengths; the current one shows the time left | Only if Spotify gives them; never made up by us |
| Queue | "Coming up": art, date, length or time left, E mark, drag handles | The queue is there; rows need the date and the time left |
| "…" menu | Save, share; play next, mark as played, go to episode, go to show, transcript | To build, without Download |

Speed on the lock screen and in the car: Apple draws that button and gives
apps no room for a panel, so it stays one button that steps through the speeds.
Before building: check which of show, episode, resume point and transcript
Spotify still gives to apps like ours.

## Speed presets of their own (owner's wish, 29 Dec)

Podcasts get a list of speed presets apart from the songs' one. The speed
bubble's row, its plus and minus, the list under More and the car's
hold-to-change follow whichever is playing. Starters for talk: 0.8, 1, 1.25,
1.5, 1.75, 2, with no reverb. Changing one list never changes the other.
Until then an episode shows the songs' presets (`SpeedChoice.row`).
