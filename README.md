<div align="center">

<img src="docs/images/icon.webp" width="128" alt="">

# Jogwheel

**A small music player that floats on your Mac. You run it with a wheel you turn.**

[![Release](https://img.shields.io/github/v/release/HaciyevAga/jogwheel?include_prereleases&label=release&color=0388CD)](https://github.com/HaciyevAga/jogwheel/releases)
[![Needs macOS 15 or later](https://img.shields.io/badge/macOS-15%2B-0388CD?logo=apple)](#install)
[![Runs on Apple silicon and Intel](https://img.shields.io/badge/Apple%20silicon%20%26%20Intel-0388CD)](#install)
[![Made with Swift 6.2](https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white)](#build)
[![MIT license](https://img.shields.io/github/license/HaciyevAga/jogwheel?color=0388CD)](LICENSE)

[![Download for Mac](https://img.shields.io/badge/Download_for_Mac-F2B632?style=for-the-badge&logo=apple&logoColor=black)](https://github.com/HaciyevAga/jogwheel/releases)

[What's new](https://github.com/HaciyevAga/jogwheel/releases) · [Features](#features) · [Install](#install) · [Use](#use) · [Guide](#guide) · [Privacy](#privacy-and-security) · [Known limits](#known-limits)

</div>

https://github.com/user-attachments/assets/7c2e27d5-8716-4a9c-9373-aafd8eefa8fa

## Features

- **Remote:** shows and controls what is playing in Apple Music, Spotify, or other apps such as YouTube Music in a browser.
- **Player:** plays your own MP3, AAC, ALAC, FLAC, WAV and AIFF files, with an equalizer, star ratings and lyrics.
- **Audiobooks:** plays M4B files by chapter, goes on where you stopped, and can read faster or slower.
- **Cover Flow:** flip through your albums, and turn a cover around to see its songs.
- **All your playlists in one list:** Apple Music, Spotify and your own files, together under Playlists. Spotify needs a one-time setup.
- **Videos, photos and notes:** plays the videos in a folder you choose, shows your photos one by one or as a slideshow with music, and opens text files.
- **Extras:** clocks, alarms, a stopwatch, your calendars, voice memos and games.

No account, no tracking, no third-party code. Free and open source.

**Private and safe by design:** Jogwheel runs in Apple's App Sandbox, can only read the folders you choose, and connects to nothing but Spotify. [See how, and check it yourself](#privacy-and-security).

<table>
  <tr>
    <td width="33%"><img src="docs/images/screen-cover-flow.webp" alt="A row of album covers, the middle one facing you."><br><b>Cover Flow</b><br>Flip through your albums</td>
    <td width="33%"><img src="docs/images/screen-now-playing.webp" alt="A song with its cover, four stars and a progress bar."><br><b>Now Playing</b><br>Stars, lyrics, volume, shuffle</td>
    <td width="33%"><img src="docs/images/screen-photos.webp" alt="A grid of small photos."><br><b>Photos</b><br>Slideshows with your music</td>
  </tr>
  <tr>
    <td><img src="docs/images/screen-clocks.webp" alt="Clocks of four cities, light by day and dark by night."><br><b>Clocks</b><br>And alarms, calendars, a stopwatch</td>
    <td><img src="docs/images/screen-rebound.webp" alt="A brick game with a paddle and a ball."><br><b>Rebound</b><br>The wheel moves the paddle</td>
    <td><img src="docs/images/screen-solitaire.webp" alt="A game of Solitaire."><br><b>Solitaire</b><br>And a quiz about your own songs</td>
  </tr>
</table>

### Three players

The colors are those of the original players from 2007 to 2009, measured from photos of real ones.

**Classic**, in silver, black and gray:

<p align="center"><img src="docs/images/jogwheel.webp" width="650" alt="Three players side by side in silver, black and gray. They show the main menu, a list of albums with covers, and the song that is playing."></p>

**Short**, a smaller player with the same screen, in silver, black, blue, green, pink and red:

<p align="center"><img src="docs/images/short.webp" width="850" alt="Six short, wide players side by side, one in each color. The black one has a black wheel, the others a white one."></p>

**Tall**, narrow with a tall screen, in silver, black, purple, blue, green, orange, yellow, pink and red:

<p align="center"><img src="docs/images/tall.webp" width="850" alt="Nine narrow players with tall screens side by side, one in each color. The silver and black ones have a black wheel, the others a white one."></p>

The Tall lies down on its side for Cover Flow and videos, and records videos with your Mac's camera:

<p align="center"><img src="docs/images/tall-side.webp" width="420" alt="A blue Tall lying on its side, with a row of album covers on the screen and the wheel on the right."></p>

Switch between them in **Settings > Player**.

### What works with what

| | Your own files | Apple Music | Spotify | Browser and other apps |
|---|:---:|:---:|:---:|:---:|
| Play, pause, skip, move through the song | ✓ | ✓ | ✓ | ✓ |
| Cover art | ✓ | ✓ | ✓ | |
| Volume with the wheel | ✓ | ✓ | ✓ | |
| Pick a playlist on the wheel | ✓ | ✓ | with Premium | |
| Cover Flow, search, stars, lyrics, equalizer | ✓ | | | |

## Install

Needs macOS 15 or later, on a Mac with Apple silicon or Intel.

1. Download `Jogwheel.dmg` from [Releases](https://github.com/HaciyevAga/jogwheel/releases), open it, and drag Jogwheel to Applications.
2. Open it. macOS will block it, because the app isn't signed with a paid Apple developer account.
3. Go to System Settings > Privacy & Security, scroll to Security, and click **Open Anyway**. You do this once per version.

## Use

<p align="center"><img src="docs/images/jogwheel.gif" width="300" alt="A silent video: turning the wheel moves through the albums, Play starts one, the wheel changes the volume, and keeping Menu pressed goes back to the main menu."></p>

| To | Wheel | Keyboard |
|---|---|---|
| Move, or change volume | Drag around the ring, or scroll with two fingers | Up / Down |
| Choose | Centre button | Return or Right |
| Go back | Menu | Esc or Left |
| Play or pause | Bottom of the ring | Space |
| Play a whole album or playlist | Highlight it, then bottom of the ring | Highlight it, then Space |
| Previous / next song | Left / right of the ring | Command-Left / Command-Right |
| Rewind / fast-forward | Keep left / right of the ring pressed | |
| Go to the main menu | Keep Menu pressed | |
| See more commands | Keep the centre button pressed | |
| Switch off | Keep the bottom of the ring pressed | |

Spin the wheel faster to speed through long lists; in your own music, a large letter shows where you are. Your albums show their covers. Turn the clicking sound off with **Clicker** in Settings. **Player** in Settings switches to another player, and **Color** changes its body. Each player remembers its own color.

## Guide

Everything in detail. Click a line to open it.

<details>
<summary><b>The player and its settings</b></summary>

Your own files pause when you unplug your headphones, or when Bluetooth headphones disconnect. Press Play to go on.

On Now Playing, the wheel changes the volume. Press the centre button to move through the song instead, and again to shuffle your own files: **Songs** mixes the list you picked, **Albums** plays the current album in order, then a random other album from your library, and so on. Shuffle is in Settings too. Browsers have no separate volume here, so for them the wheel always moves through the song.

With your own files, the centre button goes on to the stars, where the wheel rates the song, and to the lyrics, if the file has any.

Click the **Hold** switch on the top edge, or on the bottom edge of the Short, to switch the wheel and buttons off, so nothing happens by accident. Drag the body to move the player. Show, hide and quit are in the menu bar.

Choose what the main menu shows in **Settings > Main Menu**. Everything under Extras, such as Games or Calendars, can have a place of its own there too. The lettering is Chicago, from the first iPods; **Font** in Settings changes it to Helvetica, as on the iPod classic. The battery in the title bar is your Mac's.

**Playlists**, in the main menu and under Music, has the playlists of every service in one list. Choose one, and Jogwheel plays it in the right app. Settings > Apple Music and Settings > Spotify show one service at a time.

**Source**, in Settings, is normally Auto, which follows whichever app is playing. If two apps play at once, macOS decides which one you see.

Switched off, Jogwheel pauses and its screen is black. Any button wakes it. **Settings > Backlight** darkens the screen by itself when you haven't used the wheel for a while; normally it stays on. **Settings > Brightness** makes it dimmer.

</details>

<details>
<summary><b>The Tall</b></summary>

Choose **Tall** in **Settings > Player**. It does everything the classic does, with the same settings, and remembers a color of its own.

- **On its side:** Cover Flow, videos, Solitaire and Video Camera turn the player on its side, with the wheel on the right. When you leave them, it stands up again. The wheel and its buttons turn along, so Menu is then on the left. With **Reduce Motion** on in your Mac's Accessibility settings, it changes without turning.
- **Preview panel:** below the main menu, covers from your library come by, or your photos while Photos is highlighted. **Settings > General > Main Menu** switches it off.
- **Settings** has menus of its own for General, Playback and Music. For example, Clicker and Brightness are under General, EQ is under Playback, and Source and your music folders are under Music.
- **Video Camera**, in the main menu, records with your Mac's camera and microphone. Press the centre button to start, and again to stop. Menu goes to the **Camera Roll** with your recordings, which are also under Videos > Camera Videos. Keep the centre button pressed on a recording to delete it, delete all of them, or show it in Finder. A recording ends when it reaches 2 GB. Leaving the camera, switching Jogwheel off or hiding it saves the recording and ends it.

</details>

<details>
<summary><b>Videos</b></summary>

Open **Videos** in the main menu and choose a folder. Folders inside it are shown as folders. Your music pauses while a video plays, and goes on afterwards.

During a video, the wheel changes the volume. Press the centre button to move through the video instead, and again to change the brightness. **Fit to Screen**, in Videos > Settings, fills the screen and cuts off the edges.

</details>

<details>
<summary><b>Photos</b></summary>

Open **Photos** in the main menu and choose a folder. The folders inside it are its albums. Choose an album for its thumbnails, and a thumbnail to see it in full. The wheel then goes through the photos.

Press the centre button on a photo to start a slideshow, or Play on an album or a thumbnail. **Photos > Settings** has its music, the time per slide, repeat, shuffle and transitions. During a slideshow, the wheel changes the volume, or the brightness after a press of the centre button. At a video it waits: press Play to watch it, or Next to go on.

</details>

<details>
<summary><b>Notes</b></summary>

Open **Extras > Notes** and choose a folder with text files (`.txt`). The wheel scrolls through a note.

</details>

<details>
<summary><b>Your own music</b></summary>

**Music** has Cover Flow, Playlists, Artists, Albums, Songs, Genres, Composers, Audiobooks and Search. **Settings > Music Menu** picks what it shows, and can add Compilations, the albums by various artists. Next to the main menu, covers from your library come by at random.

- **Cover Flow** sorts your albums by artist. Turn the wheel to flip through them, and press the centre button to turn a cover around to its songs.
- **Search** finds artists, albums, songs and playlists you saved, wherever the letters are in the name. Pick letters with the wheel and the centre button, or type on your keyboard. Right on the ring is a space, left deletes. Menu or Return goes to the results.
- **On-The-Go** is a playlist you fill as you listen. Highlight a song, album, artist or playlist, keep the centre button pressed, and choose **Add to On-The-Go**. For a song, and on Now Playing, that menu can also open its album or its artist's songs. The playlist is under Playlists, where you can clear it, or save it as New Playlist 1, 2 and so on. To delete a saved one, keep the centre button pressed on it.

With **Reduce Motion** on in your Mac's Accessibility settings, covers change place without gliding or turning.

</details>

<details>
<summary><b>Sound</b></summary>

These are in Settings, and change how your own files sound. Videos follow only the Volume Limit:

- **EQ** has the presets of the iPod, from Acoustic to Vocal Booster.
- **Volume Limit** sets how loud your files can get. Turn the wheel to the loudest volume you want and press the centre button. A small triangle on the volume bar then marks the limit. To remove it, set it to the end of the bar.
- **Sound Check** makes all songs equally loud. Jogwheel listens to each file itself, so this also works for files without volume tags. A song that it hasn't heard yet may change its volume in the first second.

</details>

<details>
<summary><b>Audiobooks</b></summary>

**Music > Audiobooks** lists the M4B files in your music folders. They stay out of Songs, Albums and shuffle. Choose a book to see its chapters. **Resume** goes on where you stopped, and so does pressing Play on a book in the list. While a book plays, Previous and Next go from chapter to chapter. **Settings > Audiobooks** makes the reader slower or faster, without changing the voice.

</details>

<details>
<summary><b>Extras</b></summary>

- **Clocks** shows the time in other cities, next to your own. **Settings > Date & Time** has the 24-hour clock and the time in the title bar. The time itself comes from your Mac.
- **Alarms** ring once or repeat, with a tone or one of your playlists and a label. Any button stops a tone, and Play stops a playlist. **Sleep Timer**, in the same menu, switches Jogwheel off after 15 minutes to 2 hours: whatever plays pauses, and the screen goes black.
- **Alarms and the Sleep Timer only work while Jogwheel is open and your Mac is awake.** Jogwheel doesn't wake your Mac or keep it awake. It tells you about alarms you missed. A tone is as loud as your Mac's volume. A playlist follows Jogwheel's volume too, so check that neither is off.
- **Stopwatch** keeps laps and saves your sessions.
- **Calendars** shows the calendars of your Mac's Calendar app. You can't change them here.
- **Screen Lock** locks the wheel and buttons with four digits. If you forget them, press Play on the screen that asks for them, and use Touch ID or your Mac password. It keeps others from playing around with Jogwheel. It doesn't protect your files or your Mac.
- **Voice Memos** records with your Mac's microphone. You can pause, play, delete, and show a recording in Finder. Switching Jogwheel off saves the recording and ends it.
- **Games** has Solitaire, Rebound, a brick game where the wheel moves the paddle, and Song Quiz, which asks about the songs in your own files.

**Settings > Reset Settings** puts every setting back to how it was at first, and brings back the Classic. Your folders, playlists, ratings, places in audiobooks, Spotify login, recorded videos and whatever you saved in Extras stay.

</details>

<details>
<summary><b>Apple Music</b></summary>

**Playlists** shows all your songs and your playlists. If the Music app is closed, choose **Open Apple Music** there. The first time, macOS asks whether Jogwheel may control Music.

</details>

<details>
<summary><b>Spotify playlists</b></summary>

The remote works without this. To browse playlists you need Spotify Premium and your own free Client ID, because Spotify limits each ID to five people. Choose **Playlists > Connect Spotify** and follow the steps. Your playlists then appear in the same list. Spotify ends the login after about six months, and only lists songs from playlists you made; others can still be played whole.

</details>

## Privacy and security

- Runs in Apple's App Sandbox: macOS itself keeps it away from everything it isn't allowed to use.
- Connects only to Spotify: for cover art while Spotify is playing, and for playlists if you connect them.
- Can read only the folders you choose for music, videos, photos and notes, and can't change them. Ratings and your place in a book are stored on this Mac, not in the files.
- Asks for permission to control the Music and Spotify apps, and no other app. If you decline, both still work through the general route, without cover art or volume, and without Apple Music playlists.
- In Music it can play and read your library, but not change it.
- Asks for your calendars when you first open Extras > Calendars. macOS calls this full access, because it has no permission for reading alone. Jogwheel only reads them. If you decline, everything else works. To allow it later, go to System Settings > Privacy & Security > Calendars.
- Asks for the microphone when you first open Extras > Voice Memos, and only listens while you record. To allow it later, go to System Settings > Privacy & Security > Microphone.
- Asks for the camera, and for the microphone if it hasn't yet, when you first open Video Camera. The camera is only on while you see its picture, and the microphone only listens while you record. If you decline the microphone, your videos have no sound. To allow the camera later, go to System Settings > Privacy & Security > Camera.
- Your calendars and recordings never leave your Mac. Deleted recordings go to the Trash.
- Your Spotify login is read-only and stored in your Mac's keychain. Disconnect Spotify in Settings deletes it.
- Has no third-party code. The Chicago typeface is [ChicagoFLF](https://fontlibrary.org/font/chicagoflf) by Robin Casady, in the public domain.

[SECURITY.md](SECURITY.md) explains how this works, how to check your download, and how to report a problem.

macOS may ask for these permissions again after an update, and you may need to choose your folders again.

## Known limits

- Reading other apps relies on a private part of macOS. An update may break it; Apple Music, Spotify and your own files would keep working.
- Music plays a picked song on its own, so Jogwheel starts the next one. That stops if you quit Jogwheel or fix **Source** to something else. **Play All** keeps going either way.
- Cover art for browsers isn't available, and covers embedded in FLAC files aren't read. A `cover.jpg` in the folder is.
- Lyrics in WAV files aren't read.
- Ratings and places in books belong to a file's name and the two folders around it. If you rename one of these, they are gone.
- Audiobooks with copy protection don't play.
- Videos play if macOS itself can play them: MP4, M4V and MOV, but not MKV, AVI or WebM.
- Photos shows a folder of pictures. It doesn't read the library of Apple's Photos app.

## Build

Needs Xcode 26 or later.

```
scripts/test.sh
scripts/bundle.sh && open build/Jogwheel.app
```

MIT license. Not affiliated with Apple, Spotify or Google.
