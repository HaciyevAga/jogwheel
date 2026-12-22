import AppKit
import Observation
import SwiftUI

/// Connects the wheel and screen to whichever source is active.
@Observable final class PlayerModel {
    let files = LocalPlayer()
    let spotify = SpotifyApp()
    let music: AppleMusicApp
    let system = SystemNowPlaying()
    let library = MusicLibrary()
    let account: SpotifyLibrary

    private(set) var path = MenuPath()
    private(set) var goingBack = false
    private(set) var active = SourceKind.system
    private(set) var artwork: NSImage?
    private(set) var message: String?
    private(set) var isScrubbing = false
    /// Where the wheel has moved to in the song, until it stops turning.
    private(set) var scrubTarget: Double?

    var choice = SourceChoice(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: "source"); update() }
    }
    var color = BodyColor(rawValue: UserDefaults.standard.string(forKey: "bodyColor") ?? "") ?? .silver {
        didSet { UserDefaults.standard.set(color.rawValue, forKey: "bodyColor") }
    }
    var keepOnTop = UserDefaults.standard.object(forKey: "keepOnTop") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepOnTop, forKey: "keepOnTop"); onKeepOnTop(keepOnTop) }
    }

    var clicks = UserDefaults.standard.object(forKey: "clicks") as? Bool ?? true {
        didSet { UserDefaults.standard.set(clicks, forKey: "clicks") }
    }

    @ObservationIgnored var onKeepOnTop: (Bool) -> Void = { _ in }
    @ObservationIgnored var playClick: () -> Void = {}
    @ObservationIgnored var chooseFolder: () -> Void = {}
    @ObservationIgnored var showConnect: () -> Void = {}
    @ObservationIgnored private var artworkRef: ArtworkRef?
    @ObservationIgnored private var speed = WheelSpeed()
    @ObservationIgnored private var scrubCommit: Task<Void, Never>?
    @ObservationIgnored private var messageTimer: Task<Void, Never>?

    init(music: AppleMusicApp = AppleMusicApp(), account: SpotifyLibrary = SpotifyLibrary()) {
        self.music = music
        self.account = account
        files.onChange = { [weak self] in self?.update() }
        spotify.onChange = { [weak self] in self?.update() }
        music.onChange = { [weak self] in self?.update() }
        system.onChange = { [weak self] in self?.update() }
        files.onProblem = { [weak self] in self?.show($0) }
    }

    func start() {
        if library.restore() > 0 { show("A music folder isn't available. Reconnect its drive, or add it again in Settings.") }
        system.start()
        update()
    }

    func stop() { system.stop(); music.setActive(false); spotify.setActive(false) }

    // MARK: Sources

    /// The app's own controls when they work, otherwise the general route.
    private var source: any PlaybackSource {
        switch active {
        case .files: files
        case .system: system
        case .appleMusic: general(for: music) ?? music
        case .spotify: general(for: spotify) ?? spotify
        }
    }
    private func general(for app: ScriptedApp) -> SystemNowPlaying? {
        app.nowPlaying == nil && system.nowPlaying?.appID == app.bundleID ? system : nil
    }
    var nowPlaying: NowPlaying? { source.nowPlaying }
    var volume: Int? { source.volume }

    /// Why nothing is on screen, and what to do about it.
    var emptyReason: String {
        if active == .files { return "Pick a song in My Music." }
        if active == .appleMusic { return reason(for: music, "Music") }
        if active == .spotify { return reason(for: spotify, "Spotify") }
        return system.isAvailable ? "Play something in any app, or pick a song in My Music."
            : "This version of macOS won't share what other apps play. Apple Music, Spotify and My Music still work."
    }
    private func reason(for app: ScriptedApp, _ name: String) -> String { Self.reason(name, app.trouble, isRunning: app.isRunning) }
    static func reason(_ name: String, _ trouble: AppEvents.Failure?, isRunning: Bool) -> String {
        if trouble == .denied { return allow(name) }
        guard isRunning else { return "Open \(name) and play something." }
        return trouble == .noAnswer ? silent(name) : "Play something in \(name)."
    }
    private static func silent(_ name: String) -> String { "\(name) isn't answering. If macOS asks, allow Jogwheel to control it." }
    private static func allow(_ name: String) -> String { "Allow Jogwheel to control \(name) in System Settings, Privacy & Security, Automation." }

    private func update() {
        let picked = pickSource(choice: choice, current: active, filesLoaded: files.nowPlaying != nil,
                            filesPlaying: files.nowPlaying?.isPlaying ?? false,
                            systemApp: system.nowPlaying?.appID, systemPlaying: system.nowPlaying?.isPlaying ?? false)
        if picked != active { active = picked }
        music.setActive(active == .appleMusic)
        spotify.setActive(active == .spotify)
        loadArtwork(nowPlaying?.artwork)
    }

    private func loadArtwork(_ ref: ArtworkRef?) {
        guard ref != artworkRef else { return }
        artworkRef = ref
        artwork = nil
        guard let ref else { return }
        Task {
            let data: Data? = switch ref {
            case .file(let path): await Task.detached { await AudioTags.artwork(path: path) }.value
            case .spotify(let url): try? await SpotifyHTTP.shared.fetch(URLRequest(url: url)).0
            case .appleMusic(let id): await music.artwork(of: id)
            }
            if ref == artworkRef, let data, data.count < 20_000_000 { artwork = NSImage(data: data) }
        }
    }

    private func playFiles(_ tracks: [Track], at index: Int, shuffled: Bool? = nil) {
        makeWay(for: .files)
        files.play(tracks, startAt: index, shuffled: shuffled)
        open(.nowPlaying)
    }

    /// One player at a time: hush the others first, and let go of a source fixed elsewhere.
    private func makeWay(for kind: SourceKind) {
        if kind != .files { files.pause() }
        if let now = system.nowPlaying, now.isPlaying, SourceKind(app: now.appID) != kind { system.pause() }
        if active != kind, active != .system, nowPlaying?.isPlaying == true { source.pause() }
        if let fixed = choice.kind, fixed != kind { choice = .auto }
    }

    private func play(in kind: SourceKind, _ app: ScriptedApp, _ name: String, _ start: @escaping () async -> Bool) {
        makeWay(for: kind)
        show("Starting in \(name)…")
        Task {
            if await start() {
                message = nil
                active = kind
                update()
                open(.nowPlaying)
            } else {
                show(app.isDenied ? Self.allow(name) : !app.isRunning ? "\(name) couldn't be opened. Is it installed?"
                    : app.trouble == .noAnswer ? Self.silent(name) : "\(name) couldn't play that.")
            }
        }
    }

    private func playSpotify(_ uri: String, in context: String? = nil) {
        play(in: .spotify, spotify, "Spotify") { [spotify] in await spotify.play(uri: uri, in: context) }
    }

    private func playAppleMusic(_ playlist: String, song: String? = nil) {
        play(in: .appleMusic, music, "Music") { [music] in await music.play(playlist: playlist, song: song) }
    }

    // MARK: Wheel

    func press(_ button: WheelButton) {
        switch button {
        case .menu:
            if isScrubbing { isScrubbing = false } else { goingBack = true; path.back() }
        case .select:
            if path.screen == .nowPlaying {
                if volume != nil { isScrubbing.toggle() }
            } else {
                let rows = rows
                if rows.indices.contains(path.selected) { rows[path.selected].action() }
            }
        case .playPause: source.playPause()
        case .next: source.next()
        case .previous: source.previous()
        }
    }

    /// The wheel. Spinning fast speeds through long lists; the arrow keys use `turn`, so they always move one row.
    func spin(_ steps: Int) {
        turn(path.screen == .nowPlaying ? steps : speed.rows(for: steps, at: ProcessInfo.processInfo.systemUptime, of: rows.count))
    }

    func turn(_ steps: Int) {
        // At the end of a list or a bar nothing moves, so nothing clicks.
        if path.screen != .nowPlaying {
            let before = path.selected
            move(to: before + steps)
            if path.selected == before { return }
        } else if let volume, !isScrubbing {
            let wanted = max(0, min(100, volume + steps * 3))
            if wanted == volume { return }
            source.setVolume(wanted)
        } else {
            let before = scrubTarget
            scrub(steps)
            if scrubTarget == before { return }
        }
        if clicks { playClick() }
    }

    func move(to row: Int) {
        let count = rows.count
        path.select(row, of: count)
        guard path.selected > count - 10 else { return }
        switch path.screen {
        case .spotify: Task { await account.loadMorePlaylists() }
        case .liked, .playlist: Task { await account.loadMoreSongs() }
        default: break
        }
    }

    private func scrub(_ steps: Int) {
        guard let now = nowPlaying, now.duration > 0 else { return }
        scrubTarget = max(0, min(now.duration - 1, (scrubTarget ?? now.position(at: .now)) + Double(steps) * 5))
        scrubCommit?.cancel()
        scrubCommit = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let target = scrubTarget else { return }
            source.seek(to: target)
            // Give the other app a moment to report the new position.
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { scrubTarget = nil }
        }
    }

    func open(_ screen: Screen) {
        guard path.screen != screen else { return }
        goingBack = false
        isScrubbing = false
        path.open(screen)
    }

    func show(_ text: String) {
        message = text
        AccessibilityNotification.Announcement(text).post()
        messageTimer?.cancel()
        messageTimer = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { message = nil } }
    }

    // MARK: Menus

    var rows: [Row] {
        func link(_ title: String, _ screen: Screen, detail: String = "") -> Row {
            Row(title: title, detail: detail, opens: true) { [self] in open(screen) }
        }
        func songs(_ tracks: [Track], showArtist: Bool) -> [Row] {
            tracks.enumerated().map { i, t in Row(title: t.title, detail: showArtist ? t.artist : clock(t.duration)) { [self] in playFiles(tracks, at: i) } }
        }
        let addFolder = Row(title: "Add music folder…") { [self] in chooseFolder() }

        switch path.screen {
        case .nowPlaying: return []
        case .main:
            return [link("Now Playing", .nowPlaying), link("My Music", .music),
                    Row(title: "Apple Music", opens: true) { [self] in open(.appleMusic); Task { await music.loadPlaylists() } },
                    Row(title: "Spotify", opens: true) { [self] in open(.spotify); Task { await account.loadPlaylists() } },
                    link("Source", .source, detail: choice.title), link("Settings", .settings)]
        case .music:
            guard !library.songs.isEmpty else { return library.isScanning ? [] : [addFolder] }
            return [link("Artists", .artists), link("Albums", .albums), link("Songs", .songs, detail: "\(library.songs.count)"),
                    Row(title: "Shuffle all") { [self] in playFiles(library.songs, at: .random(in: library.songs.indices), shuffled: true) }, addFolder]
        case .artists: return library.artists.map { link($0, .artist($0)) }
        case .artist(let name): return library.albums(by: name).map { link($0, .album($0, by: name)) }
        case .albums: return library.albums.map { link($0, .album($0, by: nil)) }
        case .album(let album, let artist): return songs(library.songs(on: album, by: artist), showArtist: false)
        case .songs: return songs(library.songs, showArtist: true)
        case .appleMusic:
            if music.isDenied || (music.problem != nil && music.playlists.isEmpty) { return [Row(title: "Try again") { [self] in Task { await music.loadPlaylists() } }] }
            // Asking a closed app for its playlists would open it, so let the user decide.
            guard music.isRunning else {
                return [Row(title: "Open Music") { [self] in
                    Task { if await music.launch() { await music.loadPlaylists() } else { show("The Music app couldn't be opened.") } }
                }]
            }
            return music.playlists.map { p in
                Row(title: p.name, opens: true) { [self] in open(.applePlaylist(id: p.id, name: p.name)); Task { await music.open(p.id) } }
            }
        case .applePlaylist(let id, _):
            guard !music.songs.isEmpty else { return [] }
            return [Row(title: "Play all") { [self] in playAppleMusic(id) }]
                + music.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playAppleMusic(id, song: s.id) } }
        case .spotify:
            guard account.state == .connected else {
                return [Row(title: account.state == .expired ? "Connect again…" : "Connect playlists…") { [self] in showConnect() }]
            }
            return [Row(title: "Liked Songs", opens: true) { [self] in open(.liked); Task { await account.open(.liked) } }]
                + account.playlists.map { p in
                    Row(title: p.name, opens: true) { [self] in open(.playlist(id: p.id, name: p.name, uri: p.uri)); Task { await account.open(.playlist(p.id)) } }
                }
        case .liked:
            return account.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playSpotify(s.uri) } }
        case .playlist(_, _, let uri):
            return [Row(title: "Play all") { [self] in playSpotify(uri) }]
                + account.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playSpotify(s.uri, in: uri) } }
        case .source:
            return SourceChoice.allCases.map { c in Row(title: c.title, detail: c == choice ? "✓" : "") { [self] in choice = c } }
        case .color:
            return BodyColor.allCases.map { c in Row(title: c.title, detail: c == color ? "✓" : "") { [self] in color = c } }
        case .settings:
            var rows = [link("Color", .color, detail: color.title),
                        Row(title: "Keep on top", detail: keepOnTop ? "On" : "Off") { [self] in keepOnTop.toggle() },
                        Row(title: "Wheel clicks", detail: clicks ? "On" : "Off") { [self] in clicks.toggle() },
                        Row(title: "Shuffle", detail: files.shuffle ? "On" : "Off") { [self] in files.shuffle.toggle() },
                        Row(title: "Repeat", detail: files.repeatMode.title) { [self] in files.repeatMode = files.repeatMode.following },
                        addFolder]
            if !library.folders.isEmpty {
                rows.append(Row(title: "Rescan music", detail: library.isScanning ? "Scanning" : "") { [self] in library.rescan() })
                rows.append(Row(title: "Forget music folders") { [self] in files.stop(); library.removeAll(); show("Folders forgotten. Your files weren't touched.") })
            }
            if account.state == .connected {
                rows.append(Row(title: "Disconnect Spotify") { [self] in account.disconnect(); show("Spotify login deleted from this Mac.") })
            }
            return rows.map { row in
                // The list can get shorter under the selection.
                Row(title: row.title, detail: row.detail, opens: row.opens) { [self] in row.action(); path.move(by: 0, of: self.rows.count) }
            }
        }
    }

    /// Text shown under a short or empty list.
    var note: String? {
        switch path.screen {
        case .music where library.songs.isEmpty:
            library.isScanning ? "Reading your music…" : library.folders.isEmpty ? "Choose a folder of songs to play them here." : "No songs found in your folder."
        case .appleMusic where music.isDenied: Self.allow("Music")
        case .appleMusic where !music.isRunning: "Open the Music app to see your playlists here."
        case .appleMusic: music.problem ?? (music.isLoading ? "Loading…" : music.playlists.isEmpty ? "No songs in Music yet." : nil)
        case .applePlaylist: music.problem ?? (music.isLoading ? "Loading…" : music.songs.isEmpty ? "This playlist is empty." : nil)
        case .spotify where account.state == .expired: "Your Spotify login ended."
        case .spotify where account.state != .connected: "Spotify already works as a remote. Connect it to browse playlists too."
        case .spotify: account.playlistsLoad.problem ?? (account.playlistsLoad.isLoading ? "Loading…" : nil)
        case .liked, .playlist:
            account.songsLoad.problem ?? (account.songsLoad.isLoading ? "Loading…" : account.songs.isEmpty ? "Spotify only lists songs from playlists you made." : nil)
        case .source where choice == .auto: "Follows whichever app is playing."
        default: nil
        }
    }
}
