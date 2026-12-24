# The Tall

Date: 2026-12-24. Status: built.

## Why

A second kind of player next to the classic: the iPod nano (5th generation), with a narrow body, a tall screen and a camera. The source is [Apple's guide](https://cdsassets.apple.com/live/6GJYWVAV/user/ma1194_ipod_nano_5th_gen_userguide.pdf). Its pictures of the screen are 240 x 376 pixels, the real size, so sizes and colors are measured from them. In the app it is called Tall.

Settings > Player, which switches between players, comes from the 3rd generation nano's work.

## Decisions

- **One size for everything.** A pixel of the original is 0.7 points, as on the classic. That makes the screen 168 x 263 and the body 217 x 510.
- **The body's colors are measured from photos** of all nine, mostly [EveryMac's](https://everymac.com/systems/apple/ipod/specs/ipod-5th-generation-5g-nano-specs.html). Its front is round and polished, so the light falls from side to side: dark edges, and a bright streak on the right that ends sharply. In the photos, silver and black have a black wheel and the other seven a white one. The centre button has the body's color.
- **`ScreenLayout` says how large the screen is and what fits on it**: classic, tall or on its side. Most screens are the classic's and only ask it for their numbers. Only Now Playing, the preview panel and the menu behind a held centre button are views of the Tall's own, because the guide shows another layout there.
- **The body on its side is laid out, not rotated.** Only the drawing of the metal and the wheel is turned. Covers, videos and clicks then work as they do everywhere else.
- **Turning happens around the player's middle.** The window grows for a moment, so that every angle has room, and the finished picture turns in it. Near the edge of the display, the player moves over to have room to lie. Standing up again, it goes back to where it stood, unless it was moved meanwhile. With Reduce Motion it changes at once.
- **Cover Flow, videos, Solitaire and Video Camera lie on their side.** Rebound and Song Quiz fit upright. Photos stay upright too: turning the player for every wide photo while the wheel goes through an album would be restless.
- **The settings are the classic's**, sorted into General and Playback as in the guide. The settings that only Jogwheel has got a third menu, Music: the services, the source and the music folders. Font and Keep on Top are in General. Player and Color stay at the top. Picking the other player shows the same settings in one list again.
- **Preview Panel is the only new setting.** It is in Settings > General > Main Menu, and only the Tall has it. The panel shows covers from the library, and photos while Photos is highlighted.
- **Text that doesn't fit gets a little smaller** in settings with a long name and a long value, such as Time Per Slide. Names of songs are cut off, as on the classic.
- **Now Playing always shows the time of day**, as in the guide's pictures.
- **Video Camera is only on the Tall**, because the classic never had one. A menu that the user has changed gets it too, as decided for Extras.
- **It films 1280 x 720 instead of 640 x 480**, because cameras in Macs are wide. The viewfinder shows everything that is recorded, with black bars.
- **The camera is on only while the viewfinder is on the screen**, and the microphone only while recording. Switching off, hiding or quitting Jogwheel saves the recording and ends it. The sleep timer waits for it, as for a voice memo.
- **Without permission for the microphone it still films**, in silence, and says so.
- **Deleted videos go to the Trash**, like voice memos. Delete All asks first.

## The guide, item by item

Whatever isn't listed here works as on the classic; see [its checklist](2026-12-23-sixth-gen-screens-design.md).

| In the guide | Here |
|---|---|
| Body, wheel, Hold switch on the top edge (p. 4) | Done, in nine colors |
| Main menu with nine rows, preview panel (p. 9) | Done. With more than nine rows it scrolls |
| Adding and removing main menu items, turning off the preview panel (p. 10) | Done. Without the panel, eleven rows fit |
| Settings > General: Main Menu, Music Menu, Backlight, Brightness, Clicker (p. 10, 11, 45) | Done |
| Settings > General: Rotate (p. 38) | Left out. A Mac can't be turned, so Cover Flow is a menu item |
| Settings > Playback: Volume Limit, EQ, Sound Check, Audiobooks (p. 45 to 48) | Done |
| Settings > Playback: Audio Crossfade (p. 47), Mono Audio (p. 83), Energy Saver (p. 18) | Left out. The classic doesn't have them, and the settings are shared |
| Now Playing: large cover between dark bars, progress, volume, scrubber, shuffle, stars, lyrics (p. 33 to 37) | Done, in the guide's order |
| Cover Flow on its side (p. 37, 38) | Done |
| The menu behind a held centre button (p. 39) | Done, dropping from the top |
| On-The-Go, browsing by album or artist, shuffle, repeat, search (p. 41 to 45) | Done, as on the classic |
| Videos on their side (p. 49) | Done |
| Video Camera: viewfinder, recording time, blinking red light, 2 GB limit (p. 52, 53) | Done, on its side. With Reduce Motion the light doesn't blink |
| Camera Roll, Videos > Camera Videos, Delete, Delete All (p. 54, 55) | Done. Show in Finder replaces importing |
| Video effects (p. 53) | Left out |
| Photos: thumbnails, full screen, skipping a screen, first and last photo, slideshow with settings (p. 69, 70) | Done, upright |
| Voice memos (p. 74 to 76) | Done, as on the classic. Not chapter marks and labels |
| Games (p. 76) | The classic's |
| Clocks, alarms, sleep timer, stopwatch, screen lock, calendars (p. 77 to 82) | Done |
| Notes (p. 84) | Done, sixteen lines to a screen |
| Radio, pedometer, shaking, Genius, VoiceOver, spoken menus, Font Size, contacts, podcasts, disk use, everything about TVs and syncing | Not planned |

## Checks

- `TallTests` covers what fits on the screen, the settings menus, when the player lies down, the wheel on its side, the window's way there and back, and Video Camera with a camera that isn't one. The code that talks to a real camera can only be tried by hand.
- `PLAYER=tall SNAPSHOT_DIR=… swift test --no-parallel` takes pictures of every screen, upright and on its side, and of the turn.
