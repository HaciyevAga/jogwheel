# Apple Music Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Browse and play Apple Music playlists with the wheel, with volume, position and covers, and no login.

**Architecture:** Move the parts of `SpotifyApp` that any scriptable player needs into a base class, `ScriptedApp`. `SpotifyApp` and a new `AppleMusicApp` build on it. `PlayerModel` gains one more source and two screens.

**Tech Stack:** Swift 6.2, SwiftUI, Observation, NSAppleScript, Swift Testing. No new dependencies.

**Changed while building:** NSAppleScript hung on its background thread, so `AppEvents` (plain Apple events) replaced `AppScript`, for Spotify too. Music plays a picked song alone, so `AppleMusicApp` starts the next one. "All Songs" was added. Names below that mention scripts are out of date.

**Spec:** `docs/superpowers/specs/2026-12-22-apple-youtube-music-design.md` (Apple Music parts only)

## Global Constraints

- macOS 15 or later. No third-party code.
- Never launch Music because someone browsed. Only "Open Music" and playing a song may launch it.
- Only persistent IDs of exactly 16 hex digits go into scripts. Names never do.
- Sandbox: `com.apple.security.scripting-targets` for `com.apple.Music` with `com.apple.Music.playback` and `com.apple.Music.library.read`, nothing more.
- Covers are limited to 20 MB, as today.

## Review Focus

- Music is closed while the user opens Apple Music: one row, "Open Music", and Music stays closed. (Task 3)
- A song has no artist or an odd name: rows stay matched to the right song. (Task 2)
- A playlist is longer than one part: the rest loads near the end, with none skipped or repeated. (Task 2)
- The user opens a second playlist before the first has loaded: the first one's songs never appear in it. (Task 2)
- Another app is playing when a song is picked: it is paused, and a fixed Source returns to Auto. (Task 3)

---

### Task 0: Check Music on a real Mac

**Files:** none. Record the results in the spec's "Check first" table.

- [ ] Permission is granted to the terminal, and `sound volume` answers.
- [ ] `{name, persistent ID} of playlists whose special kind is none` lists the user's own playlists.
- [ ] Bulk reads of 200 songs finish within a second or two.
- [ ] `play` of a track addressed by playlist and track ID starts it, and `next track` stays in that playlist.
- [ ] `raw data of artwork 1 of current track` returns an image.
- [ ] `current track` for a song outside the library. If it fails, the basic remote covers it.
- [ ] Restore Music's volume, shuffle and stopped state afterwards.

### Task 1: Share the app control

**Files:**
- Create: `Sources/Jogwheel/ScriptedApp.swift`
- Modify: `Sources/Jogwheel/SpotifyApp.swift`, `Sources/Jogwheel/Playback.swift`
- Test: existing suite, unchanged

**Interfaces:**
- Produces:
  - `class ScriptedApp: PlaybackSource` with `init(bundleID: String, status: String)`, `let bundleID`, `nowPlaying`, `volume`, `isDenied`, `isRunning`, `onChange`, `setActive(_:)`, `pause()`, `func read(_ fields: [AppScript.Field]) -> NowPlaying?` (overridden), `func launch() async -> Bool`, `func perform(_ command: String) async -> Bool` (used by `play`).
  - `AppScript` (was `SpotifyScript`) with `run(_:reuse:) async throws -> [Field]` and `data(_:) async throws -> Data`.
  - `PlaybackSource.pause()`.

- [ ] **Step 1:** Move the code without changing behaviour. The status script returns the same eight fields for every app: state (0 stopped, 1 paused, 2 playing), title, artist, album, duration, position, volume, cover reference.
- [ ] **Step 2:** `swift test`. Expected: 28 tests pass.
- [ ] **Step 3:** Commit.

### Task 2: Apple Music app and lists

**Files:**
- Create: `Sources/Jogwheel/AppleMusicApp.swift`
- Modify: `Sources/Jogwheel/Playback.swift` (`ArtworkRef.appleMusic(String)`)
- Test: `Tests/JogwheelTests/LogicTests.swift`, suite `AppleMusicTests`

**Interfaces:**
- Consumes: `ScriptedApp`, `AppScript`.
- Produces: `final class AppleMusicApp: ScriptedApp` with
  - `struct Playlist { id, name }`, `struct Song { id, name, artist }`
  - `playlists`, `songs`, `isLoading`, `problem: String?`
  - `loadPlaylists() async`, `open(_ playlist: String) async`, `loadMoreSongs() async`
  - `play(playlist: String, song: String?) async -> Bool`, `artwork(of id: String) async -> Data?`
  - `static func isSafe(id: String) -> Bool`
  - `static func songs(from: [AppScript.Field]) -> (total: Int, songs: [Song])?`

- [ ] **Step 1:** Failing tests:
  - `onlyPersistentIDsReachScripts`: `"0123456789ABCDEF"` is safe. `""`, 15 digits, 17 digits, `"0123456789ABCDEF\n"` and `"0123456789ABCDE\""` are not.
  - `songsStayMatched`: total, names, artists and IDs in one flat list give the right songs, including an empty artist. A list whose length doesn't divide by three gives nil. A song with an unsafe ID is dropped without moving the others.
  - `closedAppIsNeverAsked`: with a bundle ID that isn't running, `loadPlaylists()` leaves no playlists and no problem.
- [ ] **Step 2:** Run `swift test --filter AppleMusicTests`. Expected: doesn't compile, `AppleMusicApp` is missing.
- [ ] **Step 3:** Implement. Songs load 200 at a time. After each wait, drop the reply unless the same playlist is still open. A cover is only returned if the current song still has the requested ID.
- [ ] **Step 4:** Run again. Expected: pass.
- [ ] **Step 5:** Commit.

### Task 3: Menus, source and playing

**Files:**
- Modify: `Sources/Jogwheel/PlayerModel.swift`, `Sources/Jogwheel/Menu.swift`, `Sources/Jogwheel/Playback.swift`
- Test: `Tests/JogwheelTests/LogicTests.swift`

**Interfaces:**
- Consumes: Task 1 and 2.
- Produces: `SourceKind.appleMusic`, `SourceKind.init(app: String?)`, `SourceChoice.appleMusic` (title "Apple Music"), `SourceChoice.kind: SourceKind?`, `Screen.appleMusic`, `Screen.applePlaylist(id: String, name: String)`, `PlayerModel.init(music: AppleMusicApp = AppleMusicApp())`.

- [ ] **Step 1:** Failing tests:
  - `autoFollowsWhatPlays` also expects `com.apple.Music` to pick `.appleMusic`; `aChosenSourceStays` also covers `.appleMusic`.
  - `mainMenuFitsWithoutScrolling`: `rows.count <= MenuView.fits`, titles in the order Now Playing, My Music, Apple Music, Spotify, Source, Settings.
  - `browsingNeverOpensMusic`: with a closed app, the Apple Music screen has one row, "Open Music".
  - `clicksOnlyWhenSomethingMoves` uses the row count instead of a fixed number.
- [ ] **Step 2:** Run. Expected: doesn't compile.
- [ ] **Step 3:** Implement. Starting a song anywhere pauses other players first and frees a Source fixed elsewhere. If permission was declined, the Apple Music screen has one row, "Try again", and says where to allow it.
- [ ] **Step 4:** Run the whole suite. Expected: pass.
- [ ] **Step 5:** Commit.

### Task 4: Permissions, documents and the real app

**Files:**
- Modify: `Resources/Jogwheel.entitlements`, `Resources/Info.plist`, `README.md`, `Tests/JogwheelTests/ManualChecks.swift`

- [ ] **Step 1:** Add the entitlement, and name Apple Music in the permission text.
- [ ] **Step 2:** Update the README: features, use, permissions and limits.
- [ ] **Step 3:** Fix the row numbers in the picture check, and add the Apple Music screens.
- [ ] **Step 4:** `scripts/bundle.sh`, then check with the built app and the Music app: permission prompt, playlists, playing, next, volume, position, cover, and that declining still leaves a remote.
- [ ] **Step 5:** `swift test`, review the whole branch, commit.
