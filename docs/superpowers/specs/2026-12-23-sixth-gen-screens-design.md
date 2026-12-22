# Sixth-generation screens

Date: 2026-12-23. Status: first round built.

## Why

Jogwheel should look and behave like a real iPod classic (6th generation), not just resemble one. The source is [Apple's guide](https://cdsassets.apple.com/live/6GJYWVAV/user/ma1195_ipod_classic_160gb_user_guide.pdf). Its pictures of the screen are 320 x 240 pixels, the real size, so sizes and colors are measured from them.

## Decisions

- **Services are in Settings.** Apple Music and Spotify left the main menu, Source stayed. Settings > Main Menu can bring them back, as the guide describes for other items.
- **All playlists are in one list**, Music > Playlists, because many people use two or three sources at once. Each playlist is tagged with its service. A service that is closed or not connected has one row in its place, which opens or connects it. Artists, Albums and Songs still list only the user's own files.
- **Chicago is the default typeface**, because the user picked it. The real 6th generation uses Helvetica, so Settings > Font offers both. Chicago is always 12 points, where its strokes are whole points. Titles with letters it lacks, such as Turkish ş or Cyrillic, appear in Helvetica.
- **The battery is the Mac's.** A Mac without one shows the plug.
- **Text is slightly larger than true scale** (19-point rows instead of 17.7), because the player is smaller on a Mac's screen than the real one in a hand. Eight rows fit, like the original.

## The guide, item by item

| In the guide | Here |
|---|---|
| Title bar: title, lock, play or pause, battery with five states (p. 8, 13) | Done |
| Main menu order, half a screen of cover (p. 8) | Done |
| Music > Playlists (p. 28) | Done, for all services together |
| Settings > Main Menu (p. 8) | Done |
| Clicker, About (p. 9) | Done. About is one list, not several screens |
| Letter while scrolling fast (p. 9) | Done for Artists, Albums and Songs. The wheel speeds up instead of jumping from letter to letter |
| Hold switch (p. 5, 7) | Done |
| Hold Menu for the main menu, hold Next or Previous to move through the song (p. 6) | Done |
| Now Playing: tilted cover, "3 of 12", shuffle and repeat icons, progress, scrubber, shuffle slider (p. 24, 25) | Done. Shuffle, repeat and "3 of 12" are for the user's own files only |
| Cover Flow (p. 26) | Next |
| Backlight timer, brightness, sleep timer, hold Play to switch off (p. 6, 8, 9, 42) | Next |
| Hold the centre button for more: On-The-Go, browse album or artist (p. 26, 28) | Later |
| Time in the title bar, clock (p. 41) | Later |
| Star ratings, lyrics (p. 26) | Later, if the sources allow it |
| Volume limit, equalizer (p. 30, 32) | Later, own files only |
| Genius, videos, photos, podcasts, games, contacts, disk use | Not planned |
