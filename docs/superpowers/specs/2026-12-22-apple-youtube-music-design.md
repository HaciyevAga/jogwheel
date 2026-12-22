# Apple Music and YouTube Music

Date: 2026-12-22. Status: approved. Apple Music is built; YouTube Music is next.

## Why

Jogwheel has a menu, playlists and full control for Spotify only. People who use Apple Music or YouTube Music should get as close to that as each service allows.

## Goals

- **Apple Music:** playlists, songs, volume, position and covers, with no login.
- **YouTube Music, remote:** works with no setup.
- **YouTube Music, playlists:** optional, for people who add their own Google key.

## Not goals

- Searching or browsing either service's full catalogue.
- Changing playlists, likes or libraries.
- Playing YouTube sound inside Jogwheel.

It would be a failure if the app asked for a login nobody needs, launched other apps just because someone scrolled past them, or shipped a shared Google key.

## Approaches

### Apple Music

| | Trade-off |
|---|---|
| **Control the Music app with Apple events (chosen)** | Same method as Spotify. No key, login or network. Depends on Apple keeping scripting working. |
| MusicKit | Needs a paid Apple developer account. |

### YouTube Music

| | Trade-off |
|---|---|
| **Remote only (chosen, the default)** | No setup, no playlists. |
| **Playlists through Google's YouTube API, with the user's own key (chosen, optional)** | Real playlists, but needs a Google Cloud project, and songs play in the browser. |
| Unofficial libraries | Reuse the browser's login cookies, unsupported by Google, can break at any time. Rejected. |
| YouTube's embedded player | Would put a video player inside Jogwheel, a different product. Rejected. |

## Do the two YouTube options work side by side?

Yes. The remote is what you have before adding a key, and it keeps working the same way afterwards. This is how Spotify already works here. Adding or removing the key only adds or removes the lists.

These limits apply, and none is caused by having both:

1. **The wheel controls the browser, not YouTube Music itself.** Jogwheel is told which app is playing, not which website. If another tab plays, the wheel controls that one. So there is no "YouTube Music" entry under Source; Auto covers it.
2. **Songs picked from a list open in the browser,** probably in a new tab each time. Jogwheel pauses what is playing first, so two songs don't overlap, but old tabs stay open.
3. **No volume or cover for browsers,** as today.
4. **The key works for one Google account:** the one that created it. The playlists must belong to that account.

## What the user sees

**Changed on 2026-12-23:** the services moved to Settings, see [the sixth-generation screens](2026-12-23-sixth-gen-screens-design.md). YouTube Music goes there too, and people can add it to the main menu.

The main menu becomes seven rows, exactly what fits without scrolling:

```
Now Playing
My Music        >
Apple Music     >
Spotify         >
YouTube Music   >
Source       Auto
Settings        >
```

### Apple Music

```
Apple Music               Road Trip
  Road Trip       >         Play all
  Focus           >         Compass     Mara Quill
  Favourite Songs >         Fog Signal  The Pilots
```

- If the Music app is closed, the menu shows one row, **Open Music**. Browsing never launches it by itself.
- The first entry is **All Songs**, so people without playlists see something too. Added after testing on a library with songs but no playlists.
- Picking a song plays it, then the rest of its playlist. "Play all" starts the playlist.
- Source gains **Apple Music**.
- macOS asks once for permission to control Music. If declined, the basic remote still works, without cover or volume, and the menu says where to allow it.
- If Music won't describe the current song to scripts, Jogwheel falls back to the basic remote for that song. This is reported since macOS 26 for songs outside the library.

### YouTube Music

```
Without a key             With a key
  Open YouTube Music        Open YouTube Music
  Connect playlists…        Liked Videos    >
                            Road Trip       >
```

- **Open YouTube Music** opens music.youtube.com in the default browser. The wheel then controls it.
- The list is called Liked Videos because Google's API offers YouTube's liked videos, not YouTube Music's own liked list. It may include videos that aren't music.
- "Play all" opens the first song with its playlist.
- Private and deleted videos are hidden. " - Topic" is removed from artist names.
- Settings gains **Disconnect YouTube** while connected.

### Connect window for YouTube

Numbered steps, like Spotify's: create a Google Cloud project, choose the **Personal** user type, enable YouTube Data API v3, create an OAuth client, paste the Client ID. It also links YouTube's Terms of Service and Google's Privacy Policy, which Google requires.

The Personal type matters: Google says it avoids app review and the seven-day login expiry. It can't be chosen later for an existing project, so the steps must say so.

### Everywhere

Starting a song in one place pauses whatever is playing in another. If Source is fixed to something else, it returns to Auto.

## How it works

### Apple Music

- Share the existing Spotify app control (polling, volume, one request at a time) between both apps. They differ only in app ID, command codes, time units and covers.
- Send plain Apple events instead of running AppleScript. Away from the main thread, AppleScript hung for good within a dozen requests in testing, and it ignored its own time limit.
- New sandbox permission: `com.apple.security.scripting-targets` for `com.apple.Music`, limited to `com.apple.Music.playback` and `com.apple.Music.library.read`. Music's scripting dictionary on macOS 27.2 offers both, and neither allows changing the library.
- Playlists and songs are addressed by persistent ID. No text is ever run as a script.
- A playlist's songs load all at once. Music refuses to give a sandboxed app only part of a list.
- Folders and built-in lists are left out, except the one with all songs.
- Covers come from the Music app, with the existing 20 MB limit.

### YouTube playlists

- Same login method as Spotify (browser login window, PKCE, refresh token in the keychain), so the shared parts are reused, with a separate keychain entry.
- Scope: `youtube.readonly` only.
- Google's documents disagree on login for Mac apps. Its sign-in library for macOS uses an "iOS" key with a custom link back to the app and no secret. Its YouTube guide recommends a "Desktop" key with a local web address, and calls custom links unsupported. We try the first: it matches our Spotify login and doesn't make Jogwheel accept incoming connections. If Google refuses it, we stop and decide together, because the second needs an extra sandbox permission.
- Each service keeps its own list of allowed hosts, so a Spotify login can never be sent to Google, or the reverse. Google's are `oauth2.googleapis.com` and `www.googleapis.com`.
- Video and playlist IDs are checked before a link is built, and links only ever go to `music.youtube.com`.
- Lists stay in memory only. Reading 50 items costs 1 of the 10,000 daily units Google gives each project.
- Disconnect cancels access at Google, then deletes the login here. If Google can't be reached, the login is still deleted, and a message says how to remove access in the Google account.

### Other files

- `Info.plist`: the permission text names Apple Music too.
- `README.md`: features, both setups, permissions, limits, and "Connects only to Spotify", which becomes Spotify and, if you connect playlists, Google.

## Check first, on a real Mac

Each of these could change the design, so they come before the code that depends on them.

| Check | If it fails | Result |
|---|---|---|
| Music reports the current song | Basic remote | Works for songs in the library. Songs outside it are untested: no subscription to test with |
| Playing a song by ID continues through its playlist | Offer "Play all" and single songs only | It doesn't, so Jogwheel starts the next song itself |
| Google accepts the custom link login with a Personal project | Stop and decide on the local-address login | |
| The API lists playlists made in YouTube Music | Stop: the optional part would lose its point | |
| A YouTube Music link starts playing by itself | Show "Press play in your browser" | |
| Liked Videos can play as a list | Open single songs from it | |

The Google checks need a Google account, so the owner has to create a key for them. The Music checks open the Music app and show a permission prompt.

## Tests

- Source choice with Apple Music playing, paused and chosen.
- Only valid IDs are played or put in links, with the same kind of hostile examples as Spotify's.
- Each service's allowed hosts refuse the other's.
- Reading playlist pages, including private, deleted and missing entries.
- Client ID format.
- The existing 28 tests keep passing. One depends on the length of the main menu and changes to match, as does the manual picture check.

## Order

Two pull requests, so Apple Music doesn't wait for Google:

1. Apple Music, with this document.
2. YouTube Music: the remote menu entry, then playlists.

## My calls, open to change

- Menu order, and "Open Music" instead of launching Music silently.
- "Liked Videos" as the name.
- No YouTube entry under Source.
- "YouTube Music" as the menu name. Google's branding rules say not to put its trademarks in your own feature names. Here it names Google's service, and the README already says Jogwheel isn't affiliated, but the rules don't address menu labels directly.
