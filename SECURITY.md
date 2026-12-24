# Security

## Report a problem

If this repository's **Security** tab has a **Report a vulnerability** button, use that: only the developer sees it. Otherwise [open an issue](https://github.com/HaciyevAga/jogwheel/issues) that says only that you found a security problem, without the details, so that we can arrange how to share them.

Only the newest version gets fixes.

## What protects you

- **The App Sandbox.** macOS itself keeps Jogwheel away from your files, except for the folders you choose, which it can only read. [Everything it may do](Resources/Jogwheel.entitlements) is in one short file.
- **One way to the network.** The app's own requests go through one function that refuses every address except Spotify's, uses HTTPS only and follows no redirects. See `SpotifyHTTP` in [SpotifyLibrary.swift](Sources/Jogwheel/SpotifyLibrary.swift). Song and video files that point to something on the internet aren't followed.
- **A careful Spotify login.** You log in on Spotify's own page, so Jogwheel never sees your password. It may only read playlists and liked songs, and the login is kept in your Mac's keychain.
- **No third-party code**, so nobody else's package can bring something in.

## Check it yourself

GitHub shows a SHA-256 for every `Jogwheel.dmg` on the [Releases](https://github.com/HaciyevAga/jogwheel/releases) page. This prints the one of your download, and they should be the same:

```
shasum -a 256 ~/Downloads/Jogwheel.dmg
```

This lists what macOS lets the installed app do:

```
codesign -d --entitlements - /Applications/Jogwheel.app
```

## What to know

- Jogwheel isn't signed with a paid Apple developer account, and Apple hasn't checked it. That is why macOS blocks it the first time. Download it only from this repository.
- No outside expert has reviewed it. The code is open, so anyone can.
- Screen Lock keeps people from playing around with the player. It doesn't protect your files or your Mac.
