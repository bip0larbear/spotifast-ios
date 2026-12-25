# Spotify iPhone app vs Spotifast: component checklist

Written 2026-12-20. "Spotify" means the current iOS app (2025-2026 builds). Spotify A/B tests a lot and changes the layout often, so any behavior marked **(verify)** should be checked on a real phone before it is built.

Our side comes from reading `Sources/*.swift` and the simulator screenshots in `screens3/` (iPhone 16 Pro Max and SE, demo data).

Legend for "Ours": **present** (works much like Spotify's), **different** (we have it, but it looks or acts differently in a way a user would notice), **missing**, **skip** (Spotify-only commercial feature that we leave out on purpose), **extra** (ours only, kept on purpose).

---

## 1. Mini player

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Floating rounded card above tab bar | Inset card with rounded corners, tinted with a color from the cover art, sitting just above the tab bar | present | `RootView.swift` `MiniPlayer`, tinted by `model.tint` |
| Cover thumbnail | About 40 pt square, small corner radius | present | |
| Title | One line, semibold. Long titles are cut off; the swipe animation shows the next title | present | |
| Subtitle: artist | Artist name in grey | present | Shown when no external output is connected |
| Subtitle: output device | When playing on AirPods, BT, a car or a Connect device, the artist line is replaced by a green device icon plus the name, e.g. "the owner's AirPods" | present | `model.outputDevice`, `OutputDevice.current()` in `AppModel.swift` |
| Devices (Connect) button | Speaker/devices icon on the right of the card, which opens the device picker. Turns green when the output is not the phone | missing | The mini player has no route button. Now Playing has `RoutePicker` |
| Add / saved button | "+" in a circle. After saving it becomes a green check circle; tapping it again opens the "Add to playlist" sheet with Liked Songs ticked | missing | No like/add on the mini player |
| Play/pause | Right-most, no background | present | Shows a spinner while loading (good) |
| Speed pill | n/a | extra | Keep it, but it takes the place Spotify uses for devices and "+" (see build order) |
| Progress line | Thin line along the bottom edge of the card | present | `MiniProgress` |
| Swipe left/right to skip | The card content slides with your finger, and the next/previous title and art slide in | different | Ours skips on release (`DragGesture` onEnded) with no follow-the-finger slide or peek of the next song |
| Swipe up / tap to open | Tap opens. Dragging up opens Now Playing interactively, with the cover morphing from the thumbnail **(verify the interactive drag)** | different | Ours: tap, or a swipe up past 40 pt, presents a `fullScreenCover` (standard slide-up, no morph) |
| Long-press | Nothing special **(verify)** | present | n/a |
| Hidden while nothing plays | Hidden until something has played | present | `model.hasTrack` |

## 2. Now Playing

### 2a. Header

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Close chevron (top left) | Down chevron | present | |
| "PLAYING FROM PLAYLIST" + name | Small caps line naming the kind (PLAYLIST / ALBUM / ARTIST / YOUR LIBRARY / SEARCH), name in bold below. Tapping it opens the source | different | We say "PLAYING FROM" without the kind. Tap opens the source, but not for Liked Songs (`source.kind != .liked`) |
| "…" button (top right) | Opens a full-height **bottom sheet** (not an iOS menu) with the art and title on top. Rows: Add to playlist, Remove from Liked/Save, Add to queue, Go to queue, Share, Go to song radio, View album, View artist(s), Song credits, Sleep timer, Hide song, Exclude from taste profile, Show Spotify Code **(verify list)** | different | Ours is a `Menu` with Add to playlist, Go to album, Go to artist, Share and Sleep timer. Missing: Like toggle, Add to queue/Go to queue, Credits, Radio, Hide |

### 2b. Cover / Canvas

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Large cover | Nearly full width (about 24 pt side margins), small radius, no shrink on pause **(verify)** | different | Ours is capped at 360 pt wide and shrinks to 0.9 on pause (Apple Music style, not Spotify) |
| Canvas looping video | 3 to 8 s looping vertical video fills the whole background behind the controls, when the artist provided one | missing | The Web API does not expose Canvas, so this would need an unofficial endpoint (low priority) |
| Swipe cover to skip | Horizontal swipe on the art skips and the next art slides in | present | `NowPlayingView` cover drag |
| Background | Gradient from the cover's dominant color | present | `LinearGradient(base → background)` |
| Tap cover | Nothing **(verify)** | different | Ours: tapping goes to the album (harmless) |

### 2c. Title row

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Title | Large bold. Long titles **scroll (marquee)** instead of being cut off | different | Ours cuts off with "…" (`lineLimit(1)`), as in the screenshot "Queue song 1 with a fairly long…" |
| Artist(s) | Grey. Each artist can be tapped. Also marquees | different | Ours: one tappable line that goes to the first artist only |
| Explicit "E" badge | Small grey "E" before the artist | missing | `Track` has no `explicit` field |
| Heart / add button | Green check circle "+" (saved) / outline "+" (not saved). A tap on a saved song opens the "Add to playlist" sheet, where Liked Songs is just one checkbox | different | Ours is a heart toggle with a toast. It works, but the icon and flow differ |
| Save animation | Brief scale bounce, green fill **(verify)** | missing | No symbol effect. Add `.symbolEffect(.bounce)` |

### 2d. Scrubber

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Track | Thin (about 4 pt) bar, white fill over translucent grey | different | Ours is a stock `Slider` with a large white knob that is always visible (very un-Spotify in the screenshot) |
| Thumb | Small dot that grows while dragging **(verify)** | different | |
| Times | Elapsed on the left, remaining as "-m:ss" on the right **(verify: some builds show total length)** | present | |
| Time preview while dragging | Times update while dragging | present | |

### 2e. Controls

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Shuffle | Off / On (green + dot) / Smart Shuffle (sparkle icon, adds recommendations) | different | Ours: on/off green, no dot under the icon. Smart Shuffle is skip |
| Previous | Restarts the song if more than about 3 s in, else previous song | present | Check that `model.previous()` restarts after 3 s **(verify ours)** |
| Play/pause | Big white circle, black glyph | present | |
| Next | | present | |
| Repeat | Off / All (green + dot) / One (green "1") | present | No active dot under the icon |
| Active-state dot under shuffle/repeat | Small green dot under the active icon | missing | One-line addition |

### 2f. Bottom row

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Devices button (left) | Bottom-left devices icon. When connected, it is replaced by a green device icon + name ("the owner's AirPods") that opens the device sheet | different | Ours: the speed pill is bottom-left; the AirPlay `RoutePicker` is on the right; the green device label hangs **under** the row (`.offset(y: 22)`) |
| Share (right) | Share icon, which opens Spotify's own share sheet (Instagram Stories, copy link, etc.) | present | `ShareLink` (system sheet, fine) |
| Queue (right) | Queue icon | present | |
| Speed pill | n/a | extra | |

### 2g. Scrollable content under the player

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Page scrolls | The Now Playing page scrolls vertically: player first, cards below | missing | Ours is a fixed `VStack`; the lyrics card is pinned to the bottom |
| Lyrics card | Card colored from the art, "Lyrics" title, live lines, "Share" and expand buttons; tap opens full-screen lyrics | present | `LyricsPreview`. No share or expand icons |
| "About the artist" card | Artist photo, name, verified tick, monthly listeners, Follow button, bio snippet; tap opens the artist page | missing | Web API has image + followers (not monthly listeners or bio) |
| Credits card | Performed by / Written by / Produced by, "Show all" | missing | Not in the public Web API; skip or approximate with album label |
| "Explore [artist]" / music videos | Short vertical video row | skip | |
| On tour / Merch | Concert dates, merch items | skip | |
| Next in queue preview card | Card showing the next song with "Open queue" **(verify; exists in some builds)** | missing | Cheap: we have the queue |

## 3. Full-screen lyrics

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Background | Solid color picked for the song | present | `LyricsView` uses the cover tint |
| Header | Chevron down, title + artist centered, "…" / flag **(verify)** | present | No "…" |
| Synced highlight | Past lines white, current line white, future lines dark/translucent; smooth scroll | present | `GlideLyrics` |
| Tap a line to seek | Tapping a line jumps there **(verify: rolled out 2024-25)** | present | |
| Auto-follow pause when you scroll, then "return" | Scrolling stops following; it resumes after a moment | present | `returnToCurrent` |
| Unsynced lyrics | Static text, with a note that lyrics are not synced | present | No "not synced" note |
| Share lyrics | Share button: choose lines and share them as a card | missing | |
| Translation / romanization | Translate toggle for foreign-language songs (2025) **(verify)** | missing | |
| Credits line | "Lyrics provided by Musixmatch" at the end | missing | We know `lyrics.source`; show it at the bottom |
| Mini controls | Scrubber + play/pause at the bottom | present | Ours also has prev/next |
| Keep screen awake | Screen stays on | present | `isIdleTimerDisabled` |
| Pull down to close | | present | Header band only |

## 4. Queue

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Presentation | Full-screen page (slides up) with a chevron/close | different | Ours: sheet (`.large`) with Close, which is fine |
| "Now playing" section | Current song with art | present | |
| "Next in queue" (user-added) | Section with "Clear queue" button in its header | different | Ours is titled "Queued by you"; "Clear upcoming" in the bottom bar clears *everything* after the current song |
| "Next from: <source>" | Rest of the context | present | |
| Drag handles always visible | Each row has a ≡ handle; drag to reorder without an Edit mode | different | Ours needs the "Edit" button first |
| Select rows (circles) → Remove / Add to queue | Tap the circles to select several, then a bottom bar shows "Remove" and "Add to queue" | missing | Ours: swipe-to-delete only |
| Shuffle / Repeat / Sleep timer buttons at the bottom | Bottom bar of the queue page holds the shuffle, repeat and timer toggles **(verify 2025 layout)** | missing | |
| Tap a row to jump | | present | `model.jump` |
| Playing indicator | Green title + animated bars | different | Green title only |
| "Autoplay" section after the context ends | "Autoplay is on: similar songs will play" | skip | No recommendations API worth relying on |

## 5. Home

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Profile avatar (top left) | Opens a side drawer: profile, What's new, Recents (listening history), Settings and privacy | different | Ours: gear icon → Settings sheet |
| Filter chips | "All / Music / Podcasts / Audiobooks" chips at the top (some regions add "Wrapped" etc.) | missing | Only "Music" makes sense for us. Could add "Playlists / Albums" chips or leave out |
| Greeting | Spotify **removed** the "Good evening" heading around 2023; Home now starts with chips + the shortcut grid **(verify)** | different | Ours shows a large greeting, which takes room |
| Shortcut grid | 2 columns × 4 rows of compact tiles (art on the left, bold name); shows the playing tile with green text and animated bars | present | `Tile`. Uses a speaker icon, not animated bars |
| Tile long-press | Context sheet for the item | present | `itemMenu` |
| "Jump back in" | Recently played albums/playlists/artists, square cards (artists round) | present | Albums only, derived from recent songs. Playlists/artists missing |
| "Recently played" | Small cards row | present | Plays songs, not contexts (Spotify's are contexts) |
| "Made For You" / Daily Mix / Discover Weekly / Release Radar / "Your top mixes" | Big recommendation shelves | missing | Discover Weekly, Release Radar and Daily Mixes are ordinary playlists in the user's library if followed; we could surface them by name. Otherwise skip |
| "New releases for you" | | missing | Web API `browse/new-releases` exists (generic); low priority |
| Pull to refresh | Not on Home **(verify)** | extra | Harmless |
| Card play button on hover/tap | n/a on iOS | n/a | |

## 6. Search

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Header | Avatar, large "Search" title, camera icon (scan Spotify Code) | different | No avatar and no camera. Camera scan is skip |
| Search field | Big white field "What do you want to listen to?" **(verify wording)**; tapping it pushes a separate full-screen search page | different | Ours: system `.searchable` grey field, "What do you want to play?" |
| Empty state: "Start browsing" / "Browse all" | Grid of colored genre/mood tiles (2 columns, rounded, with tilted art in the corner) | missing | Ours shows one line of text (screenshot 08 is mostly empty). Web API `browse/categories` gives names + icons |
| "Discover something new" | Video-snippet shelf | skip | |
| Recent searches | Shows **items** you opened (art, name, kind, × to remove each) plus "Clear recent searches" | different | Ours stores typed text only, with a clock icon; no per-row × |
| Results while typing | Live suggestions + results as you type | present | 450 ms debounce |
| Filter chips | Top / Songs / Artists / Playlists / Albums / Podcasts / Profiles; **"Top"** is the default and mixes kinds with a "Top result" first | different | Ours starts on "Songs"; no "Top" mixed view |
| Song result row | Art, title, "Song • Artist", "…" | present | `TrackRow` with swipes |
| Artist result row | Round image, "Artist" | present | |
| Tapping a song result | Plays the song, then continues with recommendations/radio **(verify)** | different | Ours plays the result list as a queue |
| No results | "Couldn't find "x"" + "Try searching again using a different spelling or keyword" | present | |
| Keyboard "Search" | Dismisses the keyboard and saves the search | present | |
| Scroll dismisses keyboard | Yes | missing | Add `.scrollDismissesKeyboard(.immediately)` |

## 7. Library

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Header | Avatar, "Your Library", search icon, "+" (create) | different | Gear icon, system search drawer, no "+" |
| Filter chips | Playlists / Podcasts / Albums / Artists / Downloaded; picking one shows an × to clear and sub-chips (By you / By Spotify / Downloaded) | different | Ours: Playlists / Albums / Artists, always one selected, no "All" mixed view, no sub-chips |
| Default mixed view | With no chip selected, playlists, albums and artists are mixed, sorted by Recents | missing | |
| Sort | "Recents / Recently added / Alphabetical / Creator / Custom order" in a bottom sheet | different | Ours: Your order / Name / Creator. Missing Recents and Recently added (Web API gives `added_at` for albums) |
| Grid/list toggle | Icon on the right of the sort row switches to a 3-column grid | missing | |
| Pinned items | Up to 4 pinned at the top, green pin icon; Liked Songs pinned by default | missing | `@AppStorage` set of pinned ids |
| Liked Songs row | Gradient heart tile, green pin, "Playlist • 1,234 songs" | different | Ours: no pin or count |
| Row subtitle | "Playlist • Owner", "Album • Artist", "Artist" | present | |
| Downloaded indicator | Green down-arrow before the subtitle | missing | We cache songs ahead (up to 2 GB) but never show it |
| Now-playing indicator | Green title + speaker icon | present | |
| Long-press / "…" | Item sheet | present | `itemMenu` (Play, Shuffle play, Share only) |
| "Add artists" / "Add podcasts & shows" rows at the end | | skip | |
| Create playlist | "+" → sheet: Playlist / Blend / Collaborative playlist | missing | See section 12 |
| Pull to refresh | **(verify)** | extra | |

## 8. Playlist page

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Back button | Plain white chevron, no text | different | Ours: system blue "‹ Your Library" (screenshot 05). Blue clashes with the dark theme |
| "Find in playlist" + "Sort" above cover | Revealed by pulling down a little at the top | different | Ours: `.searchable` drawer, no Sort |
| Cover | Centered, about 60% width, shadow; shrinks and fades as you scroll (parallax) | different | Fixed 240 pt, no scroll shrink |
| Header gradient | Cover color fading into black | present | |
| Title | Bold. For your playlists a tap renames it | present | |
| Description | Grey, from the playlist | missing | Web API has `description` |
| Owner line | Owner avatar + name (tap opens profile) | different | Text only |
| Saves + duration | "1,234 saves • 3h 20min" | different | We show songs + duration; no saves |
| Action row | Left: add-to-library (+/✓), download ↓, add collaborator, "…". Right: shuffle toggle, big green play | different | Ours: share, shuffle, play. Missing save to library, "…", download |
| Shuffle button semantics | **Toggle** (green when on), not "play shuffled" | different | Ours starts a shuffled play right away |
| Sticky play button | The green play button pins into the nav bar when you scroll past it | missing | Ours only moves the title into the bar |
| Song rows | Art, title (green if playing, with animated bars), "E" badge, green ↓ if downloaded, artist, "…" | different | No E badge, no bars, no download icon |
| Swipe right on row | Add to queue | present | |
| Swipe left on row | Spotify: swipe left on a playlist row is unused or hides the song **(verify)** | extra | Our swipe-left = Like is fine |
| "Add to this playlist" button (own playlists) | Big button under the header | missing | |
| "Recommended songs" (own playlists) | List at the bottom with "+" buttons, refreshable | missing | Web API recommendations are deprecated; skip |
| Unplayable songs | Greyed out | missing | |
| Loading | Skeleton rows | different | Ours: spinner; partial-load message is good |

## 9. Album page

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Cover, gradient | As playlist | present | |
| Artist line | Small round artist avatar + name, tap goes to artist | different | Plain subtitle text |
| "Album • 2024" | Kind + release year | missing | `release_date` is in the API |
| Action row | + (save album), download, "…", shuffle, play | different | Missing save album and "…" |
| Rows | No art, title + "E" + artist(s); no track numbers on mobile **(verify)** | present | `showCover: false` |
| Disc headers | "Disc 1 / Disc 2" for multi-disc albums | missing | |
| Footer | Full release date ("March 3, 2024"), "N songs • 45 min", © / ℗ label lines | missing | |
| "More by <artist>" shelf | | missing | We have `artistAlbums` |
| "You might also like" | **(verify)** | skip | |

## 10. Artist page

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Hero header | Full-width artist photo with the name in very large type over it; stretches when pulled down and fades into the nav bar on scroll | different | Ours: 240 pt round image like a playlist |
| Monthly listeners | "12.3M monthly listeners" | missing | The Web API gives followers, not monthly listeners; show followers or skip |
| Follow / Following button | Outline pill | missing | `PUT /me/following?type=artist` |
| "…" | Artist menu (share, radio, don't play this artist) | missing | |
| Shuffle + play | | present | |
| "Popular" | Top 5 songs, numbered 1-5, with play counts; "See more" shows 10 | different | Ours lists `artistTracks(name)`, which comes from a *search by name*, so it can include other artists. Use `GET /artists/{id}/top-tracks` (verify availability) |
| "Liked songs" by this artist | Row "You've liked N songs by X" **(verify)** | missing | |
| Artist pick | Pinned release/playlist with a note | skip | |
| "Popular releases" + "Show all discography" | Few releases, then a discography page with filters | different | Ours: full discography inline with chips (Albums / Singles & EPs / Compilations / Appears on), which works |
| "Featuring <artist>", "Fans also like", "Discovered on" playlists | Shelves | missing | Related artists API deprecated; skip |
| About | Card with photo, monthly listeners, bio | missing | |
| Tour / merch | | skip | |

## 11. Context menus (Spotify uses a bottom sheet with a header for all of these)

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Presentation | Bottom sheet: art + title + subtitle on top, then icon rows. Opened by "…" or long-press | different | Ours: iOS `contextMenu` / `Menu` (system look, row preview on long-press). Works, but looks iOS rather than Spotify |
| **Song**: Add to playlist | | present | `AddToPlaylistSheet` |
| Song: Add/Remove Liked | | present | |
| Song: Add to queue | | present | |
| Song: Play next | Not in Spotify (it only has "Add to queue") | extra | |
| Song: Remove from this playlist | | present | Own/collaborative playlists only |
| Song: Go to album / artist | "View album", "View artist" (choice sheet if several artists) | different | Ours: first artist only |
| Song: Share | | present | |
| Song: Go to song radio | | missing | Needs recommendations; skip or approximate |
| Song: Song credits | | missing | |
| Song: Hide song / Exclude from taste profile | | skip | |
| Song: Sleep timer | Only in Now Playing "…" | present | In Now Playing menu |
| **Playlist**: Play / Shuffle | Not in the sheet (you open the page) | extra | Ours has them, which is fine |
| Playlist: Edit playlist | Own playlists | missing | |
| Playlist: Add to queue | | missing | |
| Playlist: Download | | missing | |
| Playlist: Pin / Unpin | | missing | |
| Playlist: Remove from Your Library / Delete playlist | Delete asks for confirmation | missing | |
| Playlist: Make collaborative / Invite | | missing | |
| Playlist: Share | | present | |
| **Album**: Save / remove, add to playlist, add to queue, go to artist, share | | different | Ours: Play, Shuffle, Share only |
| **Artist**: Follow/Unfollow, Go to radio, Share | | different | Ours: Play, Shuffle, Share only |

## 12. Create / edit playlist

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Create from Library "+" | Sheet → "Playlist" → full-screen "Give your playlist a name" with a big field and "Create" | missing | `POST /users/{id}/playlists` |
| Create from "Add to playlist" sheet | "New playlist" button at the top of the sheet | missing | Ours: list of playlists only |
| Add to playlist sheet details | Search field, "Saved in" section with checkmarks, "Done" | different | Ours: tap a row to add right away; no search, no check of where the song already is |
| Edit: rename, description | | missing | `PUT /playlists/{id}` |
| Edit: change cover photo | Photo picker | missing | `PUT /playlists/{id}/images` (base64 JPEG) |
| Edit: reorder songs | Drag handles | missing | `PUT /playlists/{id}/tracks` with range_start |
| Edit: remove songs | Minus circles | different | Ours: via the row menu, one at a time |
| Delete playlist | Confirmation dialog | missing | `DELETE /playlists/{id}/followers` |
| Public/private toggle | | missing | |

## 13. Settings

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Entry | Avatar → "Settings and privacy" | different | Gear icon on Home and Library |
| Account | Email, plan, log out at the bottom | different | Ours: connection + pairing sections |
| Audio quality (Wi-Fi / cellular / download) | Low → Very high / Lossless (2025) | missing | Engine-dependent; add if the core supports bitrate choice |
| Audio normalization / volume level | Toggle + Loud/Normal/Quiet | missing | |
| Crossfade (0-12 s) | Slider | done, up to 8 s | not between songs in a row from one album |
| Gapless | Toggle | missing | (verify engine behavior) |
| Automix | Toggle | skip | |
| Allow explicit content | Toggle | missing | Needs the `explicit` field |
| Autoplay | Toggle | skip | |
| Equalizer | Present (uses the iOS EQ presets plus a 6-band custom EQ) | present | Ours: 10-band `EqualizerView` |
| Mono audio | | missing | Low |
| Data saver / Offline mode toggle | | missing | |
| Storage: cache size + "Clear cache" | Shows used space, delete cache / downloads | done | Settings > Storage: size, room for songs, Clear cache |
| Notifications, Privacy, Apps & devices | | skip | |
| Version / About | | missing | Show `CFBundleShortVersionString` |
| Appearance themes | n/a (dark only) | extra | |
| Developer sections | n/a | extra | Consider hiding them behind a toggle |
| Speed per song | n/a | extra | |

## 14. Lock screen / Control Center / system

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Now Playing info (art, title, artist, album) | | present | `updateLockScreen` |
| Scrubbing | | present | `changePlaybackPositionCommand` |
| Prev / play / next | | present | |
| Like button on lock screen | Spotify shows a "+"/like control via `likeCommand`/`feedback` **(verify; not consistently visible)** | missing | `MPRemoteCommandCenter.likeCommand` |
| Skip-back-15 / speed | No (music) | extra | Ours: seek buttons are re-purposed for speed nudge; check the lock screen still shows prev/next, not ±15 |
| AirPods controls (double/triple tap, squeeze) | Next / previous | present | Remote commands |
| Pause on headphones unplugged | | present | `watchHeadphones` |
| Resume after a call | | present | `watchInterruptions` |
| Home Screen widget | Spotify has a widget with recently played **(verify)** | missing | WidgetKit, low priority |
| Control Center control (iOS 18) | **(verify)** | missing | `ControlWidget` |
| Live Activity / Dynamic Island | Uses the system Now Playing in the Island, no custom Live Activity **(verify)** | present | System handles it |
| Siri / Shortcuts | "Play X on Spotify" | present | `PlayerIntents.swift`, `SongIntents.swift` |
| Universal links (open.spotify.com) / share extension | Opens links in-app | missing | `onOpenURL` + associated domains are not possible for spotify.com; a share extension or "Paste link" could work |
| Handoff / Spotify Connect to other devices | Plays on speakers, PC, TV | missing | Connect is skip; AirPlay works through `RoutePicker` |

## 15. CarPlay

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| CarPlay app icon | Full CarPlay app | missing | Needs the `com.apple.developer.carplay-audio` entitlement + `CPTemplateApplicationSceneDelegate` |
| Tabs: Home / Your Library / Browse / Search | `CPTabBarTemplate` with list templates | missing | |
| Now Playing template | Shuffle, repeat, like, "Up Next" queue button | different | Without the CarPlay entitlement we only show in CarPlay's generic "Now Playing" app via `MPNowPlayingInfoCenter` (and our `changePlaybackRateCommand` speed button) **(verify that this shows for an app without the entitlement)** |
| Voice ("Hey Siri play …") in the car | | present | App Intents |

## 16. Gestures

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Tap the current tab | Scrolls to the top; a second tap pops to the root **(verify order)** | different | Ours rebuilds the whole tab (`.id(resets[...])`), which pops and resets in one tap, and also throws away loaded state |
| Tap the status bar to scroll to top | Works | different | **Probably broken**: all three tabs stay alive in a `ZStack` (opacity 0), and iOS only scrolls to top when exactly one on-screen scroll view has `scrollsToTop`. Check on a device |
| Edge swipe back | | present | `NavigationStack` |
| Swipe right on song row → queue | Green fill, queue icon, haptic at threshold | present | `TrackRow` |
| Swipe left on song row | **(verify)** | extra | Ours: like |
| Long-press row → menu | Opens the bottom sheet | present | System context menu |
| Mini player swipe to skip | | different | No follow-the-finger |
| Mini player drag up → Now Playing | Interactive | different | Threshold, then present |
| Now Playing drag down to close | Interactive, follows the finger | present | |
| Cover swipe to skip | | present | |
| Lyrics pull down | | present | |
| Pull to refresh | Library **(verify)** | present | |
| Drag to reorder in queue | Handles always visible | different | Needs Edit |
| Pinch / double tap | None | n/a | |
| Scroll dismisses keyboard | Search | missing | |

## 17. Haptics and animations

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| Like/add | Haptic + bounce of the "+" turning into a green check | different | Haptic + toast, no icon animation |
| Swipe-to-queue threshold haptic | | present | |
| Mini player → Now Playing transition | Shared-element: thumbnail grows into the big cover | different | Standard `fullScreenCover`. Use `matchedGeometryEffect` in an overlay, or iOS 18 `.navigationTransition(.zoom)` |
| Equalizer bars on the playing row/tile | Animated green bars | different | Static `speaker.wave.2.fill`. Use `Image(systemName: "waveform").symbolEffect(.variableColor.iterative)` or custom bars |
| Title marquee | | missing | |
| Header collapse / cover shrink on scroll | | missing | |
| Play/pause morph | Icon swap | present | `.contentTransition(.symbolEffect(.replace))` on playlist page |
| Skeleton loading | Grey shimmering placeholders | present | Grey placeholders (no shimmer) |
| Toast/snackbar | Bottom pill "Added to Liked Songs" with "Change" action | different | Ours has no action button (Spotify's "Change" opens the playlist picker) |

## 18. Errors, offline, empty states

| Element | What Spotify does | Ours | Notes |
|---|---|---|---|
| No connection banner | "No internet connection" bar; only downloaded music playable; other rows greyed | missing | We have `NWPathMonitor` (`watchNetwork`) but no visible banner |
| Offline mode toggle | Settings | missing | |
| Downloads | Download playlists/albums; Downloaded filter | missing | We cache songs ahead but you cannot choose to download |
| Song can't play | Toast "This song isn't available" and the row is greyed | different | Errors go to a toast |
| Lyrics unavailable | Card hidden entirely | different | Ours shows a "No lyrics found" card, which takes up room (screenshot 11). Hide the card when there are none |
| Empty Library / playlist | Illustrated empty state + "Find songs" button | different | Plain grey text (`Notice`) |
| Empty search | Browse tiles | missing | |
| Retry | Retry buttons | present | `Notice` retry |
| Not signed in | Login wall | different | `ConnectCard` (fine for our setup) |

---

## Build order

Ranked by how much a daily user would notice. Each line has an implementation hint.

1. **Mini player: devices button + "+" (save) button.** Add `RoutePicker` (or an icon that opens it, green when `outputDevice != nil`) and a save/check toggle between the speed pill and play. To fit, shrink the speed pill to text only.
2. **Scrubber looks like Spotify's.** Replace `Slider` with a custom `GeometryReader` bar (4 pt capsule, 12 pt thumb that grows to 16 pt while dragging, `DragGesture(minimumDistance: 0)`).
3. **Now Playing bottom row: device on the left.** Move the green device label + `RoutePicker` to bottom-left in the row itself, not offset under it. Put speed next to share/queue on the right.
4. **Make Now Playing scroll, with lyrics / about-artist cards below.** Wrap the content in a `ScrollView` with the player sized to `containerRelativeFrame(.vertical)`. Hide the lyrics card when there are no lyrics.
5. **Search empty state: Browse-all genre tiles + item-based recent searches.** `GET /browse/categories` → `LazyVGrid` of colored tiles. Store recent opened `MusicItem`s/`Track`s (Codable in `@AppStorage`) with a × per row.
6. **Title marquee on Now Playing and the mini player.** A small `MarqueeText` view: measure with `GeometryReader` and animate an `offset` with `.linear.repeatForever` after a 2 s pause.
7. **Animated "now playing" bars** on rows, tiles and library. `Image(systemName: "waveform").symbolEffect(.variableColor.iterative, isActive: model.playing)`, or three `Capsule`s driven by `TimelineView(.animation)`.
8. **Search "Top" filter as default.** Add a "Top" chip that shows the best artist/album card first, then 4 songs, then mixed rows.
9. **Playlist page action row:** save-to-library toggle, "…" sheet, shuffle as a *toggle* (green), sticky play button in the toolbar once scrolled. Use `ToolbarItem(placement: .topBarTrailing)` driven by the existing `titleInBar` flag.
10. **Library: pins, grid/list toggle, Recents sort, mixed "All" view.** `@AppStorage("pinned")` set of ids; a `LazyVGrid(columns: 3)` alternative; sort by last opened (store timestamps when an item is opened or played).
11. **Create playlist / New playlist in "Add to playlist".** `POST /users/{user_id}/playlists`, then insert into `library.playlists`; a full-screen name field with `.focused` and a "Create" button.
12. **Artist page:** hero image header (`ScrollView` with stretchy `GeometryReader` header), Follow button (`PUT/DELETE /me/following?type=artist`), Popular = `GET /artists/{id}/top-tracks` numbered 1-5 with "See more".
13. **Now Playing "…" as a Spotify bottom sheet** with Like, Add to queue, Go to queue, Credits, Sleep timer. A `.sheet` with `.presentationDetents([.medium, .large])`, art header, and icon rows. Reuse it for song rows' "…" so all menus look the same.
14. **Mini player → Now Playing shared transition + follow-the-finger skip.** `matchedGeometryEffect` on the cover inside a `ZStack` overlay (instead of `fullScreenCover`). For skips, move `offset` with the drag and peek at the next track's art.
15. **Offline banner + greyed unplayable rows.** Publish `isOnline` from the existing `NWPathMonitor`; show a thin "No internet connection" bar above the mini player; `opacity(0.4)` on rows that are not cached when offline.
16. **Status-bar scroll-to-top / tab re-tap.** Render only the visible tab's `ScrollView` (or `.scrollDisabled` + `UIScrollView.scrollsToTop = false` on hidden ones). On re-tap, use `ScrollViewReader.scrollTo(top)` first and pop on a second tap, instead of `.id` resetting.
17. **Album page details:** "Album • year", artist avatar, footer with release date, © / ℗ and "More by artist". `GET /albums/{id}` gives `release_date`, `label`, `copyrights`.
18. **Queue page polish:** always-visible drag handles (`.environment(\.editMode, .constant(.active))` with `.deleteDisabled` and select circles), "Clear queue" only for user-queued songs, bottom shuffle/repeat/timer buttons.
19. **Explicit "E" badges + Allow explicit setting.** Parse `explicit` into `Track`; add a small `Text("E")` in a rounded grey box.
20. **Playlist edit:** rename/description (`PUT /playlists/{id}`), cover photo (`PhotosPicker` → `PUT /playlists/{id}/images`), reorder, delete with `confirmationDialog`.
21. **Like-button animation + toast "Change" action.** `.symbolEffect(.bounce, value: liked)` and a button in `ToastLabel` that opens `AddToPlaylistSheet`.
22. **Lyrics extras:** "Lyrics provided by …" footer from `lyrics.source`, share-lines card (`ImageRenderer` → `ShareLink`).
23. **Settings: Clear cache + storage used, version, crossfade/normalization** (if the core engine supports them).
24. **Back button style:** plain white chevron with no title. `.toolbarRole(.editor)` or a custom `ToolbarItem` + `.navigationBarBackButtonHidden`, keeping the edge swipe via `interactivePopGestureRecognizer`.
25. **Home:** drop or shrink the greeting, add "Playlists / Albums / Artists" chips, and include playlists/artists in "Jump back in" (`GET /me/player/recently-played` context URIs).
26. **CarPlay app** (needs Apple's CarPlay audio entitlement). `CPTemplateApplicationSceneDelegate`, `CPTabBarTemplate` with Library/Recent lists, `CPNowPlayingTemplate` buttons for shuffle/repeat/speed.
27. **Lock screen like** (`MPRemoteCommandCenter.likeCommand`, verify it shows), a home screen widget and an iOS 18 Control Center control. Lowest priority.
