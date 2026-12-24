# A second player: the Short

Date: 2026-12-24. Status: built.

## Why

Jogwheel gets a second player next to the classic: the iPod nano (3rd generation), called the Short in the app. The source is [Apple's guide](https://web.archive.org/web/20121119013313id_/http://manuals.info.apple.com/en_US/iPod_nano_3rd_gen_Features_Guide.pdf) in the Wayback Machine, because Apple's site no longer has it. Its pictures of the screen are 320 x 240 pixels, the real size. The screens are almost the classic's, so this page only says what differs from [the classic's](2026-12-23-sixth-gen-screens-design.md).

## Decisions

### Switching players

- **Settings > Player lists the players.** Classic is the default, also for people who update, and Reset Settings goes back to it.
- **A player is one value in one file** (`Classic.swift`, `Short.swift`): its size, colors, body, the edge with the Hold switch, and what differs on its screen. A new player is a new file and one entry in `Player.all`.
- **Each player remembers its own color.** The color people picked before this version stays, as the classic's.
- **The middle of the window's top edge stays in place** when the size changes, and the window moves only as far as it must to stay on the display.
- **Everything else is shared:** menus, music, settings and what is playing. Switching doesn't stop the music.

### The body

- **The screen is as large as the classic's**, 226 x 170 points, so every screen fits unchanged. The real body is 69.8 x 52.3 mm around a 2-inch screen, which makes ours 291 x 388.
- **The rest is from the drawing in the guide (p. 5) and [a photo of the front](https://commons.wikimedia.org/wiki/File:IPod_nano_3g_black.jpg).** They agree to within a point or two. The centre button is almost half the wheel; on the classic it is about a third.
- **The Hold switch is on the bottom edge**, left of the middle. The message that Hold is on names the right edge.
- **The colors are measured from photos of real ones**, corrected so that the white wheel is white. `Short.swift` lists them. One color is less certain: the only good photo of a green one was taken in orange light, which hides how much red is in it. That part is from Apple's own picture.
- **The colors are named silver, black, blue, green, pink and red.** Black is the only one with a dark wheel.

### The screen

The pictures of the main menu (p. 9) and Now Playing (p. 26) were compared with the same two in the classic's guide (p. 8 and 24). Three things differ:

| | Classic | Short |
|---|---|---|
| Blue of the highlight, the bars and the play icon | Lighter | Deeper |
| Battery | 24 x 12 pixels | 20 x 10 pixels |
| Title of Now Playing | On the left | In the middle of the title bar |

- **"Now Playing" stands in the middle because the guide shows it there.** Two photos of real ones ([1](https://www.flickr.com/photos/48877356@N00/3604774211), [2](https://www.flickr.com/photos/franganillo/3572419273/)) show it on the left, perhaps with other software. `centersNowPlaying` in `Short.swift` switches it. With Time in Title on, the title stays on the left, because the time needs the space.
- **The scroll bar, the sliders and the calendar's flags use the deeper blue too**, though the guide doesn't show them, so that no screen mixes two blues.
- **Where the guide behaves differently, the classic's behavior stays**, so that nobody has to learn two players:
  - Names that begin with a number or symbol come after Z, not before A (p. 7).
  - Keeping the centre button pressed opens a menu with Add to On-The-Go, instead of adding the song right away (p. 28).

## The guide, item by item

"As on the classic" means the same code, with the limits in the classic's checklist.

| In the guide | Here |
|---|---|
| The body: wheel, centre button, Hold switch on the bottom edge (p. 5) | Done. Not the headphones port and the Dock connector, which are on the edge you don't see |
| Hold switch, with an orange bar (p. 6, 8) | Done |
| Buttons: hold Menu, Play, Next or Previous; Play on an album or playlist (p. 6) | As on the classic |
| Unplugging the headphones pauses (p. 6) | As on the classic |
| Cover Flow (p. 7) | As on the classic |
| Letter while scrolling fast (p. 7) | As on the classic, with numbers after Z |
| Search (p. 7, 8) | As on the classic |
| Clicker (p. 8) | As on the classic |
| Title bar: title, lock, play or pause, battery with five states (p. 9, 16) | Done, with the smaller battery |
| Main menu order, half a screen of cover (p. 9) | As on the classic, with Playlists and without Podcasts |
| Settings > Main Menu and Music Menu (p. 9, 27) | As on the classic |
| Backlight timer, brightness (p. 9, 10) | As on the classic. The backlight is normally always on |
| About, Reset Settings (p. 10) | As on the classic. Reset Settings also goes back to the Classic |
| Now Playing: tilted cover, stars, "1 of 13", shuffle and repeat icons, progress, scrubber (p. 26) | Done, with the title in the middle |
| Shuffle and repeat (p. 27) | As on the classic |
| On-The-Go (p. 27, 28) | As on the classic, with a menu instead of adding right away |
| Star ratings, lyrics (p. 28, 30) | As on the classic |
| Volume limit, Sound Check, equalizer (p. 29, 30) | As on the classic |
| Covers in the album lists (p. 31) | As on the classic |
| Audiobooks, with their own speed (p. 32) | As on the classic |
| Videos (p. 38) | As on the classic |
| Photos and slideshows (p. 43 to 45) | As on the classic |
| Date and time, clocks (p. 47, 48) | As on the classic |
| Alarms, sleep timer, stopwatch (p. 48, 49) | As on the classic |
| Games (p. 49) | As on the classic |
| Screen lock (p. 50, 51) | As on the classic |
| Calendars, notes, voice memos (p. 53, 54) | As on the classic |
| Podcasts, contacts, disk use, Settings > Language, FM radio, everything about TVs and syncing | Not planned, like on the classic |
