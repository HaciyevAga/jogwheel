# Sixth-generation screens

Date: 2026-12-23. Status: second round built.

## Why

Jogwheel should look and behave like a real iPod classic (6th generation), not just resemble one. The source is [Apple's guide](https://cdsassets.apple.com/live/6GJYWVAV/user/ma1195_ipod_classic_160gb_user_guide.pdf). Its pictures of the screen are 320 x 240 pixels, the real size, so sizes and colors are measured from them.

## Decisions

- **Services are in Settings.** Apple Music and Spotify left the main menu, Source stayed. Settings > Main Menu can bring them back, as the guide describes for other items.
- **Playlists is in the main menu from the start**, unlike on the original, and in Music too. People who had just connected Spotify didn't know where to find their playlists.
- **All playlists are in one list**, Playlists, because many people use two or three sources at once. Each playlist is tagged with its service. A service that is closed or not connected has one row in its place, which opens or connects it. Artists, Albums and Songs still list only the user's own files.
- **Chicago is the default typeface**, because the user picked it. The real 6th generation uses Helvetica, so Settings > Font offers both. Chicago is always 12 points, where its strokes are whole points. Titles with letters it lacks, such as Turkish ş or Cyrillic, appear in Helvetica.
- **The battery is the Mac's.** A Mac without one shows the plug.
- **Text is slightly larger than true scale** (19-point rows instead of 17.7), because the player is smaller on a Mac's screen than the real one in a hand. Eight rows fit, like the original.
- **Album lists have taller rows.** The guide mentions their covers but doesn't show them, so they are measured from [The Gadgeteer's photo](https://the-gadgeteer.com/assets/apple-ipod-classic-26.jpg): 55 of the original's 240 pixels, which is 38.5 points here. Four rows fit.
- **Headphones that go away pause the music, other outputs don't.** An AirPlay speaker leaves macOS's list as soon as another output is chosen, so a missing output alone doesn't mean anything was unplugged. Bluetooth and USB speakers count as headphones, because macOS doesn't tell them apart.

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
| Play on a highlighted album or playlist plays all of it (p. 6) | Done. Spotify can't start Liked Songs as a whole |
| Covers in the album lists (p. 26) | Done. The original also has "All Songs" above an artist's albums |
| Shuffle: Off, Songs, Albums (p. 25, 29) | Done, for the user's own files only |
| Unplugging the headphones pauses (p. 6) | Done, for the user's own files only. Bluetooth headphones too |
| Now Playing: tilted cover, "3 of 12", shuffle and repeat icons, progress, scrubber, shuffle slider (p. 24, 25) | Done. Shuffle, repeat and "3 of 12" are for the user's own files only |
| Cover Flow (p. 26) | Next |
| Backlight timer, brightness, hold Play to switch off (p. 6, 8, 9) | Next |
| Sleep timer (p. 42) | Done. It needs Jogwheel open and the Mac awake |
| Hold the centre button for more: On-The-Go, browse album or artist (p. 26, 28) | Later |
| Time in the title bar, 24-hour clock, clocks for other time zones (p. 41) | Done. The time comes from the Mac, so there is nothing to set |
| Star ratings, lyrics (p. 26) | Later, if the sources allow it |
| Volume limit, equalizer (p. 30, 32) | Later, own files only |
| Search (p. 30) | Later |
| The main menu's slideshow of random covers | Later. The cover shown is the current song's |
| Extras: alarms (p. 42) | Done. They need Jogwheel open and the Mac awake, and play at the volume that is set |
| Extras: stopwatch (p. 42, 43) | Done |
| Extras: calendars (p. 45) | Done, read only. To Do's are left out: they are in Reminders, which needs a permission of its own |
| Extras: screen lock (p. 43, 44) | Done. Touch ID or the Mac password replaces unlocking through iTunes |
| Extras: voice memos (p. 46) | Done, with the Mac's microphone |
| Extras: notes | Later |
| Games (p. 43) | Done: solitaire, a brick game and a quiz about the user's own songs, all drawn for Jogwheel |
| Audiobooks, with their own speed (p. 33) | Later |
| Settings > Music Menu (p. 30) | Later |
| Sound Check (p. 31) | Later, own files only |
| Settings > Reset Settings (p. 9) | Done. It keeps music folders, playlists, ratings, the Spotify login and whatever was saved in Extras |
| Names that begin with a number or symbol come after Z (p. 9) | Later. Here they come first |
| Genius, videos, photos, podcasts, contacts, disk use, Settings > Language | Not planned |
