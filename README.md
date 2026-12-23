# Jogwheel

A small music player that floats on your Mac. You run it with a wheel you turn.

<p align="center"><img src="docs/images/jogwheel.webp" width="650" alt="Three players side by side in silver, black and gray. They show the main menu, a list of albums with covers, and the song that is playing."></p>

- **Remote:** shows and controls what is playing in Apple Music, Spotify, or other apps such as YouTube Music in a browser.
- **Player:** plays your own MP3, AAC, ALAC, FLAC, WAV and AIFF files, with an equalizer, star ratings and lyrics.
- **Audiobooks:** plays M4B files by chapter, goes on where you stopped, and can read faster or slower.
- **Cover Flow:** flip through your albums, and turn a cover around to see its songs.
- **All your playlists in one list:** Apple Music, Spotify and your own files, together under Playlists. Spotify needs a one-time setup.
- **Videos, photos and notes:** plays the videos in a folder you choose, shows your photos one by one or as a slideshow with music, and opens text files.
- **Extras:** clocks, alarms, a stopwatch, your calendars, voice memos and games.

Needs macOS 15 or later. No account, no tracking.

## Install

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

Spin the wheel faster to speed through long lists; in your own music, a large letter shows where you are. Your albums show their covers, four to a screen. Turn the clicking sound off with **Clicker** in Settings. **Color** in Settings changes the body to silver, black or gray.

Your own files pause when you unplug your headphones, or when Bluetooth headphones disconnect. Press Play to go on.

On Now Playing, the wheel changes the volume. Press the centre button to move through the song instead, and again to shuffle your own files: **Songs** mixes the list you picked, **Albums** plays the current album in order, then a random other album from your library, and so on. Shuffle is in Settings too. Browsers have no separate volume here, so for them the wheel always moves through the song.

With your own files, the centre button goes on to the stars, where the wheel rates the song, and to the lyrics, if the file has any.

Click the **Hold** switch on the top edge to switch the wheel and buttons off, so nothing happens by accident. Drag the body to move the player. Show, hide and quit are in the menu bar.

Choose what the main menu shows in **Settings > Main Menu**. If you changed it in an earlier version, switch on the new items there: Videos, Photos and Extras. The lettering is Chicago, from the first iPods; **Font** in Settings changes it to Helvetica, as on the iPod classic. The battery in the title bar is your Mac's.

**Playlists**, in the main menu and under Music, has the playlists of every service in one list. Choose one, and Jogwheel plays it in the right app. Settings > Apple Music and Settings > Spotify show one service at a time.

**Source**, in Settings, is normally Auto, which follows whichever app is playing. If two apps play at once, macOS decides which one you see.

Switched off, Jogwheel pauses and its screen is black. Any button wakes it. **Settings > Backlight** darkens the screen by itself when you haven't used the wheel for a while; normally it stays on. **Settings > Brightness** makes it dimmer.

### Videos

Open **Videos** in the main menu and choose a folder. Folders inside it are shown as folders. Your music pauses while a video plays, and goes on afterwards.

During a video, the wheel changes the volume. Press the centre button to move through the video instead, and again to change the brightness. **Fit to Screen**, in Videos > Settings, fills the screen and cuts off the edges.

### Photos

Open **Photos** in the main menu and choose a folder. The folders inside it are its albums. Choose an album for its thumbnails, and a thumbnail to see it in full. The wheel then goes through the photos.

Press the centre button on a photo to start a slideshow, or Play on an album or a thumbnail. **Photos > Settings** has its music, the time per slide, repeat, shuffle and transitions. During a slideshow, the wheel changes the volume, or the brightness after a press of the centre button. At a video it waits: press Play to watch it, or Next to go on.

### Notes

Open **Extras > Notes** and choose a folder with text files (`.txt`). The wheel scrolls through a note.

### Your own music

**Music** has Cover Flow, Playlists, Artists, Albums, Songs, Genres, Composers, Audiobooks and Search. **Settings > Music Menu** picks what it shows, and can add Compilations, the albums by various artists. Next to the main menu, covers from your library come by at random.

- **Cover Flow** sorts your albums by artist. Turn the wheel to flip through them, and press the centre button to turn a cover around to its songs.
- **Search** finds artists, albums, songs and playlists you saved, wherever the letters are in the name. Pick letters with the wheel and the centre button, or type on your keyboard. Right on the ring is a space, left deletes. Menu or Return goes to the results.
- **On-The-Go** is a playlist you fill as you listen. Highlight a song, album, artist or playlist, keep the centre button pressed, and choose **Add to On-The-Go**. For a song, and on Now Playing, that menu can also open its album or its artist's songs. The playlist is under Playlists, where you can clear it, or save it as New Playlist 1, 2 and so on. To delete a saved one, keep the centre button pressed on it.

With **Reduce Motion** on in your Mac's Accessibility settings, covers change place without gliding or turning.

### Sound

These are in Settings, and change how your own files sound. Videos follow only the Volume Limit:

- **EQ** has the presets of the iPod, from Acoustic to Vocal Booster.
- **Volume Limit** sets how loud your files can get. Turn the wheel to the loudest volume you want and press the centre button. A small triangle on the volume bar then marks the limit. To remove it, set it to the end of the bar.
- **Sound Check** makes all songs equally loud. Jogwheel listens to each file itself, so this also works for files without volume tags. A song that it hasn't heard yet may change its volume in the first second.

### Audiobooks

**Music > Audiobooks** lists the M4B files in your music folders. They stay out of Songs, Albums and shuffle. Choose a book to see its chapters. **Resume** goes on where you stopped, and so does pressing Play on a book in the list. While a book plays, Previous and Next go from chapter to chapter. **Settings > Audiobooks** makes the reader slower or faster, without changing the voice.

### Extras

- **Clocks** shows the time in other cities, next to your own. **Settings > Date & Time** has the 24-hour clock and the time in the title bar. The time itself comes from your Mac.
- **Alarms** ring once or repeat, with a tone or one of your playlists and a label. Any button stops a tone, and Play stops a playlist. **Sleep Timer**, in the same menu, switches Jogwheel off after 15 minutes to 2 hours: whatever plays pauses, and the screen goes black.
- **Alarms and the Sleep Timer only work while Jogwheel is open and your Mac is awake.** Jogwheel doesn't wake your Mac or keep it awake. It tells you about alarms you missed. A tone is as loud as your Mac's volume. A playlist follows Jogwheel's volume too, so check that neither is off.
- **Stopwatch** keeps laps and saves your sessions.
- **Calendars** shows the calendars of your Mac's Calendar app. You can't change them here.
- **Screen Lock** locks the wheel and buttons with four digits. If you forget them, press Play on the screen that asks for them, and use Touch ID or your Mac password. It keeps others from playing around with Jogwheel. It doesn't protect your files or your Mac.
- **Voice Memos** records with your Mac's microphone. You can pause, play, delete, and show a recording in Finder. Switching Jogwheel off saves the recording and ends it.
- **Games** has Solitaire, Rebound, a brick game where the wheel moves the paddle, and Song Quiz, which asks about the songs in your own files.

**Settings > Reset Settings** puts every setting back to how it was at first. Your folders, playlists, ratings, places in audiobooks, Spotify login and whatever you saved in Extras stay.

### Apple Music

**Playlists** shows all your songs and your playlists. If the Music app is closed, choose **Open Apple Music** there. The first time, macOS asks whether Jogwheel may control Music.

### Spotify playlists

The remote works without this. To browse playlists you need Spotify Premium and your own free Client ID, because Spotify limits each ID to five people. Choose **Playlists > Connect Spotify** and follow the steps. Your playlists then appear in the same list. Spotify ends the login after about six months, and only lists songs from playlists you made; others can still be played whole.

## Privacy and security

- Runs in Apple's App Sandbox.
- Connects only to Spotify: for cover art while Spotify is playing, and for playlists if you connect them.
- Can read only the folders you choose for music, videos, photos and notes, and can't change them. Ratings and your place in a book are stored on this Mac, not in the files.
- Asks for permission to control the Music and Spotify apps, and no other app. If you decline, both still work through the general route, without cover art or volume, and without Apple Music playlists.
- In Music it can play and read your library, but not change it.
- Asks for your calendars when you first open Extras > Calendars. macOS calls this full access, because it has no permission for reading alone. Jogwheel only reads them. If you decline, everything else works. To allow it later, go to System Settings > Privacy & Security > Calendars.
- Asks for the microphone when you first open Extras > Voice Memos, and only listens while you record. To allow it later, go to System Settings > Privacy & Security > Microphone.
- Your calendars and recordings never leave your Mac. Deleted recordings go to the Trash.
- Your Spotify login is read-only and stored in your Mac's keychain. Disconnect Spotify in Settings deletes it.
- Has no third-party code. The Chicago typeface is [ChicagoFLF](https://fontlibrary.org/font/chicagoflf) by Robin Casady, in the public domain.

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
swift test
scripts/bundle.sh && open build/Jogwheel.app
```

MIT license. Not affiliated with Apple, Spotify or Google.
