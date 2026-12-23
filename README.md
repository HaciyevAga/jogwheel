# Jogwheel

A small music player that floats on your Mac. You run it with a wheel you turn.

<p align="center"><img src="docs/images/jogwheel.webp" width="650" alt="Three players side by side in silver, black and gray. They show the main menu, a list of albums with covers, and the song that is playing."></p>

- **Remote:** shows and controls what is playing in Apple Music, Spotify, or other apps such as YouTube Music in a browser.
- **Player:** plays your own MP3, AAC, ALAC, FLAC, WAV and AIFF files.
- **All your playlists in one list:** Apple Music, Spotify and your own files, together under Playlists. Spotify needs a one-time setup.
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

Spin the wheel faster to speed through long lists; in your own music, a large letter shows where you are. Your albums show their covers, four to a screen. Turn the clicking sound off with **Clicker** in Settings. **Color** in Settings changes the body to silver, black or gray.

Your own files pause when you unplug your headphones, or when Bluetooth headphones disconnect. Press Play to go on.

On Now Playing, the wheel changes the volume. Press the centre button to move through the song instead, and again to shuffle your own files: **Songs** mixes the list you picked, **Albums** plays the current album in order, then a random other album from your library, and so on. Shuffle is in Settings too. Browsers have no separate volume here, so for them the wheel always moves through the song.

Click the **Hold** switch on the top edge to switch the wheel and buttons off, so nothing happens by accident. Drag the body to move the player. Show, hide and quit are in the menu bar.

Choose what the main menu shows in **Settings > Main Menu**. The lettering is Chicago, from the first iPods; **Font** in Settings changes it to Helvetica, as on the iPod classic. The battery in the title bar is your Mac's.

**Playlists**, in the main menu and under Music, has the playlists of every service in one list. Choose one, and Jogwheel plays it in the right app. Settings > Apple Music and Settings > Spotify show one service at a time.

**Source** is normally Auto, which follows whichever app is playing. If two apps play at once, macOS decides which one you see.

### Extras

If you changed your main menu before, switch on **Extras** in Settings > Main Menu.

- **Clocks** shows the time in other cities, next to your own. **Settings > Date & Time** has the 24-hour clock and the time in the title bar. The time itself comes from your Mac.
- **Alarms** ring once or repeat, with a tone or one of your playlists and a label. Any button stops a tone, and Play stops a playlist. **Sleep Timer**, in the same menu, stops the music after 15 minutes to 2 hours.
- **Alarms and the Sleep Timer only work while Jogwheel is open and your Mac is awake.** Jogwheel doesn't wake your Mac or keep it awake. It tells you about alarms you missed. Alarms play at the volume that is set, so check that it isn't off.
- **Stopwatch** keeps laps and saves your sessions.
- **Calendars** shows the calendars of your Mac's Calendar app. You can't change them here.
- **Screen Lock** locks the wheel and buttons with four digits. If you forget them, press Play on the screen that asks for them, and use Touch ID or your Mac password. It keeps others from playing around with Jogwheel. It doesn't protect your files or your Mac.
- **Voice Memos** records with your Mac's microphone. You can pause, play, delete, and show a recording in Finder.
- **Games** has Solitaire, Rebound, a brick game where the wheel moves the paddle, and Song Quiz, which asks about the songs in your own files.

**Settings > Reset Settings** puts every setting back to how it was at first. Your music folders, playlists, ratings, Spotify login and whatever you saved in Extras stay.

### Apple Music

**Playlists** shows all your songs and your playlists. If the Music app is closed, choose **Open Apple Music** there. The first time, macOS asks whether Jogwheel may control Music.

### Spotify playlists

The remote works without this. To browse playlists you need Spotify Premium and your own free Client ID, because Spotify limits each ID to five people. Choose **Playlists > Connect Spotify** and follow the steps. Your playlists then appear in the same list. Spotify ends the login after about six months, and only lists songs from playlists you made; others can still be played whole.

## Privacy and security

- Runs in Apple's App Sandbox.
- Connects only to Spotify: for cover art while Spotify is playing, and for playlists if you connect them.
- Can read only the music folders you choose, and can't change them.
- Asks for permission to control the Music and Spotify apps, and no other app. If you decline, both still work through the general route, without cover art or volume, and without Apple Music playlists.
- In Music it can play and read your library, but not change it.
- Asks for your calendars when you first open Extras > Calendars. macOS calls this full access, because it has no permission for reading alone. Jogwheel only reads them. If you decline, everything else works. To allow it later, go to System Settings > Privacy & Security > Calendars.
- Asks for the microphone when you first open Extras > Voice Memos, and only listens while you record. To allow it later, go to System Settings > Privacy & Security > Microphone.
- Your calendars and recordings never leave your Mac. Deleted recordings go to the Trash.
- Your Spotify login is read-only and stored in your Mac's keychain. Disconnect Spotify in Settings deletes it.
- Has no third-party code. The Chicago typeface is [ChicagoFLF](https://fontlibrary.org/font/chicagoflf) by Robin Casady, in the public domain.

macOS may ask for these permissions again after an update, and you may need to add your music folder again.

## Known limits

- Reading other apps relies on a private part of macOS. An update may break it; Apple Music, Spotify and your own files would keep working.
- Music plays a picked song on its own, so Jogwheel starts the next one. That stops if you quit Jogwheel or fix **Source** to something else. **Play All** keeps going either way.
- Cover art for browsers isn't available, and covers embedded in FLAC files aren't read. A `cover.jpg` in the folder is.

## Build

Needs Xcode 26 or later.

```
swift test
scripts/bundle.sh && open build/Jogwheel.app
```

MIT license. Not affiliated with Apple, Spotify or Google.
