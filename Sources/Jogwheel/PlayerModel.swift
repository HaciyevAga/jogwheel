import AppKit
import Observation
import SwiftUI

/// What the bottom of Now Playing shows, and so what the wheel changes there.
nonisolated enum Bar: Sendable { case progress, volume, position, shuffle, rating, lyrics }

/// Connects the wheel and screen to whichever source is active.
@Observable final class PlayerModel {
    let files = LocalPlayer()
    let spotify = SpotifyApp()
    let music: AppleMusicApp
    let system = SystemNowPlaying()
    let library = MusicLibrary()
    let covers = SmallCovers()
    let lyrics = Lyrics()
    let flowCovers = FlowCovers()
    let slideshow = Slideshow()
    let power = BatteryMonitor()
    let headphones = Headphones()
    let extras = Extras()
    let backlight = Backlight()
    let media = MediaCenter()
    let account: SpotifyLibrary
    let onTheGo: OnTheGo
    let search = Search()

    var path = MenuPath() {
        didSet {
            if path.screen != oldValue.screen { files.volumeTrial = path.screen == .volumeLimit ? files.volume : nil }
            mediaMoved()
        }
    }
    var popup: Popup?
    private(set) var goingBack = false
    private(set) var active = SourceKind.system
    private(set) var artwork: NSImage?
    private(set) var message: String?
    private(set) var bar = Bar.progress
    /// Shown large over a list while the wheel speeds through it.
    private(set) var letter: String?
    /// The Hold switch. While it is on, the wheel and buttons do nothing.
    var isLocked = false
    /// Where the wheel has moved to in the song, until it stops turning.
    private(set) var scrubTarget: Double?

    var choice = SourceChoice(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(choice.rawValue, forKey: "source"); update() }
    }
    var player = Player.named(UserDefaults.standard.string(forKey: "player")) {
        didSet { UserDefaults.standard.set(player.id, forKey: "player"); onPlayer() }
    }
    /// Every player's own color. Up to 0.5 there was only the classic, and its color was saved alone.
    var colors = UserDefaults.standard.dictionary(forKey: "bodyColor") as? [String: String] ?? UserDefaults.standard.string(forKey: "bodyColor").map { ["classic": $0] } ?? [:] {
        didSet { UserDefaults.standard.set(colors, forKey: "bodyColor") }
    }
    var color: BodyColor {
        get { player.color(colors[player.id]) }
        set { colors[player.id] = newValue.id }
    }
    var keepOnTop = UserDefaults.standard.object(forKey: "keepOnTop") as? Bool ?? true {
        didSet { UserDefaults.standard.set(keepOnTop, forKey: "keepOnTop"); onKeepOnTop(keepOnTop) }
    }

    var clicks = UserDefaults.standard.object(forKey: "clicks") as? Bool ?? true {
        didSet { UserDefaults.standard.set(clicks, forKey: "clicks") }
    }

    var typeface = Typeface(rawValue: UserDefaults.standard.string(forKey: "typeface") ?? "") ?? .chicago {
        didSet { UserDefaults.standard.set(typeface.rawValue, forKey: "typeface") }
    }

    var mainMenu = MainItem.savedMenu {
        didSet {
            UserDefaults.standard.set(mainMenu.map(\.rawValue), forKey: "mainMenu")
            UserDefaults.standard.set(MainItem.allCases.map(\.rawValue), forKey: "mainMenuOffered")
        }
    }

    var musicMenu = (UserDefaults.standard.stringArray(forKey: "musicMenu")?.compactMap(MainItem.init)).map(Set.init) ?? MainItem.standardOfMusic {
        didSet { UserDefaults.standard.set(musicMenu.map(\.rawValue), forKey: "musicMenu") }
    }

    @ObservationIgnored var onKeepOnTop: (Bool) -> Void = { _ in }
    /// Fits the window to the player that was picked.
    @ObservationIgnored var onPlayer: () -> Void = {}
    @ObservationIgnored var playClick: () -> Void = {}
    @ObservationIgnored var chooseFolder: () -> Void = {}
    @ObservationIgnored var chooseMediaFolder: (FileLibrary) -> Void = { _ in }
    @ObservationIgnored var showConnect: () -> Void = {}
    /// Brings the player to the front when an alarm goes off.
    @ObservationIgnored var onAlarm: () -> Void = {}
    @ObservationIgnored private var artworkRef: ArtworkRef?
    @ObservationIgnored private var speed = WheelSpeed()
    @ObservationIgnored private var scrubCommit: Task<Void, Never>?
    @ObservationIgnored private var messageTimer: Task<Void, Never>?
    @ObservationIgnored private var barTimer: Task<Void, Never>?
    @ObservationIgnored private var letterTimer: Task<Void, Never>?

    init(music: AppleMusicApp = AppleMusicApp(), account: SpotifyLibrary = SpotifyLibrary(), onTheGo: OnTheGo = OnTheGo()) {
        self.music = music
        self.account = account
        self.onTheGo = onTheGo
        onTheGo.onProblem = { [weak self] in self?.show($0) }
        files.onChange = { [weak self] in self?.update() }
        files.albums = { [library] in library.albums }
        spotify.onChange = { [weak self] in self?.update() }
        music.onChange = { [weak self] in self?.update() }
        system.onChange = { [weak self] in self?.update() }
        files.onProblem = { [weak self] in self?.show($0) }
        headphones.onGone = { [files, media] in files.pause(); media.video.pause() }
        connectMedia()
        connectAlarms()
    }

    func start() {
        if library.restore() > 0 { show("A music folder isn't available. Reconnect its drive, or add it again in Settings.") }
        power.start()
        headphones.start()
        system.start()
        backlight.light()
        update()
        extras.alarms.start()
    }

    func stop() { extras.alarms.stop(); extras.stopwatch.stop(); extras.memos.save(); files.savePlace(); power.stop(); system.stop(); music.setActive(false); spotify.setActive(false) }

    // MARK: Sources

    /// The app's own controls when they work, otherwise the general route.
    var source: any PlaybackSource {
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
        if active == .files { return "Pick a song in the Music menu." }
        if active == .appleMusic { return reason(for: music, "Music") }
        if active == .spotify { return reason(for: spotify, "Spotify") }
        return system.isAvailable ? "Play something in any app, or pick a song in the Music menu."
            : "This version of macOS won't share what other apps play. Apple Music, Spotify and your own files still work."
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
        // Someone pressed a media key on the keyboard.
        if files.nowPlaying?.isPlaying == true { media.video.pause() }
        let picked = pickSource(choice: choice, current: active, filesLoaded: files.nowPlaying != nil,
                            filesPlaying: files.nowPlaying?.isPlaying ?? false,
                            systemApp: system.nowPlaying?.appID, systemPlaying: system.nowPlaying?.isPlaying ?? false)
        if picked != active { active = picked; show(.progress) }
        music.setActive(active == .appleMusic)
        spotify.setActive(active == .spotify)
        loadArtwork(nowPlaying?.artwork)
        lyrics.load(active == .files ? files.song?.path : nil) { [weak self] in if self?.bar == .lyrics { self?.show(.progress) } }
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

    /// Plays all of an album or playlist.
    func play(_ list: Playable) {
        switch list {
        case .files(let tracks): playFiles(tracks)
        case .appleMusic(let id): playAppleMusic(id)
        case .spotify(let uri): playSpotify(uri)
        }
    }

    func playFiles(_ tracks: [Track], at index: Int? = nil, shuffled: ShuffleMode? = nil, from start: Double? = nil) {
        makeWay(for: .files)
        files.play(tracks, startAt: index, shuffled: shuffled, from: start)
        if !media.show.isOn { open(.nowPlaying) }
    }

    /// One player at a time: hush the others first, and let go of a source fixed elsewhere.
    private func makeWay(for kind: SourceKind) {
        if kind != .files { files.pause() }
        if let now = system.nowPlaying, now.isPlaying, SourceKind(app: now.appID) != kind { system.pause() }
        if active != kind, active != .system, nowPlaying?.isPlaying == true { source.pause() }
        if let fixed = choice.kind, fixed != kind { choice = .auto }
    }

    /// Quiet for a video, or to switch off. Says whether music was playing.
    func pauseMusic() -> Bool {
        guard let now = nowPlaying, now.isPlaying else { return false }
        source.pause()
        return true
    }
    /// Whatever makes a sound or moves: an alarm, a recording or a quiz needs the player to itself.
    func pausePlaying() {
        pauseShow()
        _ = pauseMusic()
        media.video.pause()
    }
    func resumeMusic() { if nowPlaying?.isPlaying == false { source.playPause() } }

    private func play(in kind: SourceKind, _ app: ScriptedApp, _ name: String, _ start: @escaping () async -> Bool) {
        makeWay(for: kind)
        let isForSlides = media.show.isOn
        show("Starting in \(name)…")
        Task {
            if await start() {
                message = nil
                active = kind
                update()
                if !isForSlides { open(.nowPlaying) }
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
        if stopsAlarm(button) { return }
        guard !isLocked else { return show("Hold is on. Click the switch on the \(player.hold == .top ? "top" : "bottom") edge to turn it off.") }
        if backlight.wakes() { return }
        backlight.light()
        if lockTakes(button) || popupTakes(button) || searchTakes(button) || coverFlowTakes(button) || mediaTakes(button) || extraTakes(button) { return }
        switch button {
        case .menu:
            if bar != .progress, bar != .volume { show(.progress) } else { back() }
        case .select:
            if path.screen == .nowPlaying {
                // Without a volume, the wheel always moves through the song.
                let bars: [Bar] = [.progress] + (volume == nil ? [] : [.position]) + (active == .files && files.song?.isBook != true ? [.shuffle] : [])
                    + (active == .files && files.song != nil ? [.rating] : []) + (lyrics.text == nil ? [] : [.lyrics])
                show(bars[((bars.firstIndex(of: bar) ?? 0) + 1) % bars.count])
            } else if let volume = files.volumeTrial { files.volumeLimit = volume } else { highlighted?.action() }
        case .playPause: if let list = highlighted?.plays { play(list) } else { playPause() }
        case .next: source.next()
        case .previous: source.previous()
        }
    }

    func back() { goingBack = true; show(.progress); path.back() }
    func playPause() { source.playPause() }

    /// A button that is kept down. Menu goes to the main menu, Next and Previous move through the song, the centre button offers more commands, Play switches off. Says whether it did anything.
    func hold(_ button: WheelButton) -> Bool {
        guard !isLocked, !extras.isCovering, !backlight.isOff else { return false }
        backlight.light()
        if button == .playPause { switchOff(); return true }
        if button == .select { return !isTyping && openCommands() }
        if isTyping, button == .previous { search.delete(); return true }
        guard popup == nil && !isTyping || button == .menu else { return false }
        popup = nil
        if coverFlowTakes(button) { return true }
        if let didSomething = mediaHolds(button) { return didSomething }
        if button != .menu, case .extra(let extra) = path.screen, extra.usesSides { return false }
        switch button {
        case .menu where path.screen != .main:
            goingBack = true
            show(.progress)
            path.home()
            return true
        case .next, .previous: return scrub(button == .next ? 1 : -1)
        default: return false
        }
    }

    /// The wheel. Spinning fast speeds through long lists; the arrow keys use `turn`, so they always move one row.
    func spin(_ steps: Int, at time: Double = ProcessInfo.processInfo.systemUptime) {
        guard path.screen != .nowPlaying, popup == nil, !isTyping, !extras.isCovering else { return turn(steps) }
        let wanted = speed.rows(for: steps, at: time, of: count)
        turn(wanted)
        guard abs(wanted) > abs(steps), let first = selectedName?.first else { return }
        letter = first.uppercased()
        letterTimer?.cancel()
        letterTimer = Task { try? await Task.sleep(for: .milliseconds(600)); if !Task.isCancelled { letter = nil } }
    }

    /// What the wheel moves through. Thousands of photos aren't worth thousands of rows.
    var count: Int { mediaCount ?? rows.count }

    var highlighted: Row? {
        guard !extras.isCovering else { return nil }
        let rows = rows
        return rows.indices.contains(path.selected) ? rows[path.selected] : nil
    }

    /// The selected row's name, in the long lists sorted by name.
    private var selectedName: String? {
        let i = path.selected
        return switch path.screen {
        case .artists where library.artists.indices.contains(i): library.artists[i]
        case .albums where library.albums.indices.contains(i): library.albums[i].name
        case .songs where library.songs.indices.contains(i): library.songs[i].title
        case .browse(let screen): name(at: i, on: screen)
        default: nil
        }
    }

    /// Anything but the progress and the lyrics goes away by itself once the wheel rests.
    private func show(_ bar: Bar) {
        self.bar = bar
        barTimer?.cancel()
        guard bar != .progress, bar != .lyrics else { return }
        barTimer = Task { try? await Task.sleep(for: .seconds(bar == .volume ? 2 : 6)); if !Task.isCancelled { self.bar = .progress } }
    }

    func turn(_ steps: Int) {
        guard !isLocked, !backlight.isOff else { return }
        backlight.light()
        // At the end of a list or a bar nothing moves, so nothing clicks.
        if let moved = coverTurns(steps) ?? popupTurns(steps) ?? searchTurns(steps) ?? mediaTurns(steps) ?? extraTurns(steps) {
            guard moved else { return }
        } else if path.screen == .volumeLimit {
            guard turnVolumeLimit(steps) else { return }
        } else if path.screen != .nowPlaying {
            let before = path.selected
            move(to: before + steps)
            if path.selected == before { return }
        } else if bar == .shuffle {
            show(.shuffle)
            // One choice at a time, or a flick would always skip the middle one.
            let all = ShuffleMode.allCases, wanted = all.firstIndex(of: files.shuffle)! + steps.signum()
            guard all.indices.contains(wanted) else { return }
            files.shuffle = all[wanted]
        } else if bar == .lyrics {
            guard lyrics.scroll(steps) else { return }
        } else if bar == .rating {
            show(.rating)
            let before = files.rating
            files.rating = max(0, min(5, before + steps.signum()))
            if files.rating == before { return }
        } else if let volume, bar != .position {
            show(.volume)
            let wanted = max(0, min(active == .files ? files.volumeLimit : 100, volume + steps * 3))
            if wanted == volume { return }
            source.setVolume(wanted)
        } else {
            if bar == .position { show(.position) }
            let before = scrubTarget
            // Otherwise it would take a hundred turns to get through a long book.
            guard scrub(steps, by: files.song?.isBook == true && active == .files ? max(5, files.sound.duration / 240) : 5), scrubTarget != before else { return }
        }
        if clicks { playClick() }
    }

    func move(to row: Int) {
        let count = count
        path.select(row, of: count)
        guard path.selected > count - 10 else { return }
        switch path.screen {
        case .spotify, .playlists, .media(.slideMusic): Task { await account.loadMorePlaylists() }
        case .liked, .playlist: Task { await account.loadMoreSongs() }
        default: break
        }
    }

    private func scrub(_ steps: Int, by seconds: Double = 5) -> Bool {
        guard let now = nowPlaying, now.duration > 0 else { return false }
        scrubTarget = max(0, min(now.duration - 1, (scrubTarget ?? now.position(at: .now)) + Double(steps) * seconds))
        scrubCommit?.cancel()
        scrubCommit = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let target = scrubTarget else { return }
            source.seek(to: target)
            // Give the other app a moment to report the new position.
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { scrubTarget = nil }
        }
        return true
    }

    func open(_ screen: Screen) {
        popup = nil
        guard path.screen != screen else { return }
        goingBack = false
        show(.progress)
        path.open(screen)
    }

    /// Back to a screen the user came through.
    func back(to screen: Screen) {
        goingBack = true
        show(.progress)
        while path.screen != screen, path.screen != .main { path.back() }
    }

    func show(_ text: String) {
        message = text
        AccessibilityNotification.Announcement(text).post()
        messageTimer?.cancel()
        messageTimer = Task { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { message = nil } }
    }

    // MARK: Menus

    var rows: [Row] {
        let addFolder = Row(title: "Add Music…") { [self] in chooseFolder() }

        switch path.screen {
        case .nowPlaying, .volumeLimit: return []
        case .main: return MainItem.allCases.filter(mainMenu.contains).map(row)
        case .music:
            guard !library.isEmpty else { return [row(.playlists)] + (library.isScanning ? [] : [addFolder]) }
            return MainItem.ofMusic.filter(musicMenu.contains).map(row) + [addFolder]
        case .playlists: return playlistRows
        case .artists: return library.artists.map { link($0, .artist($0), all: Part(artist: $0)) }
        case .artist(let name): return [allSongs(Part(artist: name))] + library.albums(by: name).map { albumRow($0, .album($0.name, by: name), counts: true) }
        case .albums: return library.albums.map { albumRow($0, .album($0.name, by: nil)) }
        case .album(let album, let artist): return songRows(library.songs(on: album, by: artist), showArtist: false)
        case .songs: return songRows(library.songs, showArtist: true)
        case .browse(let screen): return rows(for: screen)
        case .appleMusic:
            if appleMusicFailed { return [Row(title: "Try Again") { [self] in Task { await loadAppleMusic() } }] }
            return music.isRunning ? applePlaylists() : [openAppleMusic]
        case .applePlaylist(let id, _):
            guard !music.songs.isEmpty else { return [] }
            return [Row(title: "Play All") { [self] in playAppleMusic(id) }]
                + music.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playAppleMusic(id, song: s.id) } }
        case .spotify:
            guard account.state == .connected else {
                return [Row(title: account.state == .expired ? "Connect Again…" : "Connect Playlists…") { [self] in showConnect() }]
            }
            return spotifyPlaylists()
        case .liked:
            return account.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playSpotify(s.uri) } }
        case .playlist(_, _, let uri):
            return [Row(title: "Play All") { [self] in playSpotify(uri) }]
                + account.songs.map { s in Row(title: s.name, detail: s.artist) { [self] in playSpotify(s.uri, in: uri) } }
        case .extra(let extra): return rows(for: extra)
        case .source:
            return SourceChoice.allCases.map { c in Row(title: c.title, detail: c == choice ? "✓" : "") { [self] in choice = c } }
        case .color:
            return player.colors.map { c in choice(c.title, c.id == color.id) { [self] in color = c } }
        case .player:
            return Player.all.map { p in choice(p.title, p.id == player.id) { [self] in player = p } }
        case .settings:
            var rows = [link("About", .about), link("Player", .player, detail: player.title), link("Color", .color, detail: color.title), row(.appleMusic), row(.spotify), row(.source),
                        Row(title: "Shuffle", detail: files.shuffle.title) { [self] in files.shuffle = files.shuffle.following },
                        Row(title: "Repeat", detail: files.repeatMode.title) { [self] in files.repeatMode = files.repeatMode.following },
                        link("Main Menu", .mainMenu), link("Music Menu", .browse(.musicMenu)), volumeLimitRow,
                        link("Backlight", .media(.backlight), detail: Backlight.title(backlight.time)), link("Brightness", .media(.brightness)), bookSpeedRow, equalizerRow,
                        Row(title: "Sound Check", detail: files.soundCheck ? "On" : "Off") { [self] in files.soundCheck.toggle() },
                        Row(title: "Clicker", detail: clicks ? "On" : "Off") { [self] in clicks.toggle() },
                        link("Date & Time", .extra(.dateAndTime)),
                        Row(title: "Font", detail: typeface.title) { [self] in typeface = typeface.other },
                        Row(title: "Keep on Top", detail: keepOnTop ? "On" : "Off") { [self] in keepOnTop.toggle() },
                        addFolder]
            if !library.folders.isEmpty {
                rows.append(Row(title: "Rescan Music", detail: library.isScanning ? "Scanning" : "") { [self] in library.rescan() })
                rows.append(Row(title: "Forget Music Folders") { [self] in files.stop(); library.removeAll(); show("Folders forgotten. Your files weren't touched.") })
            }
            if account.state == .connected {
                rows.append(Row(title: "Disconnect Spotify") { [self] in account.disconnect(); show("Spotify login deleted from this Mac.") })
            }
            rows.append(link("Reset Settings", .extra(.reset)))
            return rows.map { row in
                // The list can get shorter under the selection.
                Row(title: row.title, detail: row.detail, opens: row.opens) { [self] in row.action(); path.move(by: 0, of: self.rows.count) }
            }
        case .media(let screen): return rows(for: screen)
        case .mainMenu:
            // Settings always stays, or there would be no way back here.
            return MainItem.allCases.filter { $0 != .settings }.map { item in
                Row(title: item.title, detail: mainMenu.contains(item) ? "✓" : "") { [self] in mainMenu.formSymmetricDifference([item]) }
            }
        case .equalizer: return equalizerRows
        case .audiobooks: return bookRows
        case .audiobook(let book): return chapterRows(of: book)
        case .bookSpeed: return bookSpeedRows
        case .about:
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
            return [("Songs", library.songs.count), ("Albums", library.albums.count), ("Artists", library.artists.count)].map { Row(title: $0, detail: $1.formatted()) {} }
                + [Row(title: "Battery", detail: power.battery.level.formatted(.percent.precision(.fractionLength(0)))) {}, Row(title: "Version", detail: version) {}]
        }
    }

    // MARK: Playlists

    /// Spotify comes last, because its list grows at the end while you scroll.
    var playlistRows: [Row] { ownPlaylists + appleMusicPart + spotifyPart }
    func loadPlaylists() {
        Task { await loadAppleMusic() }
        Task { await account.loadPlaylists() }
    }

    private var appleMusicFailed: Bool { music.isDenied || (music.problem != nil && music.playlists.isEmpty) }
    /// Asking a closed app for its playlists would open it, so the user decides.
    private var openAppleMusic: Row { Row(title: "Open Apple Music") { [self] in show("Opening Apple Music…"); Task { await loadAppleMusic(opening: true) } } }

    private func applePlaylists(tag: String = "") -> [Row] {
        music.playlists.map { p in
            Row(title: p.name, detail: tag, opens: true, plays: .appleMusic(p.id)) { [self] in open(.applePlaylist(id: p.id, name: p.name)); Task { await music.open(p.id) } }
        }
    }
    /// Spotify can't start Liked Songs as a whole, so Play leaves that row alone.
    private func spotifyPlaylists(tag: String = "") -> [Row] {
        [Row(title: "Liked Songs", detail: tag, opens: true) { [self] in open(.liked); Task { await account.open(.liked) } }]
            + account.playlists.map { p in
                Row(title: p.name, detail: tag, opens: true, plays: .spotify(p.uri)) { [self] in open(.playlist(id: p.id, name: p.name, uri: p.uri)); Task { await account.open(.playlist(p.id)) } }
            }
    }

    /// Each service's part of the list of all playlists, or the one row that gets it there. A failed service links to its own screen, which says why.
    var appleMusicPart: [Row] {
        appleMusicFailed ? [row(.appleMusic)] : music.isRunning ? applePlaylists(tag: account.state == .connected ? "Apple" : "") : [openAppleMusic]
    }
    var spotifyPart: [Row] {
        guard account.state == .connected else { return [Row(title: "Connect Spotify…") { [self] in showConnect() }] }
        return spotifyPlaylists(tag: music.isRunning && !music.playlists.isEmpty ? "Spotify" : "") + (account.playlistsLoad.problem == nil ? [] : [row(.spotify)])
    }

    func loadAppleMusic(opening: Bool = false) async {
        let before = appleMusicPart.count
        if opening {
            guard await music.launch() else { return show("The Music app couldn't be opened.") }
            message = nil
        }
        await music.loadPlaylists()
        path.insert(appleMusicPart.count - before, at: ownPlaylists.count + before, in: .playlists)
    }

    func row(_ item: MainItem) -> Row {
        let action: () -> Void = switch item {
        case .music: { [self] in open(.music) }
        case .playlists: { [self] in open(.playlists); loadPlaylists() }
        case .artists: { [self] in open(.artists) }
        case .albums: { [self] in open(.albums) }
        case .songs: { [self] in open(.songs) }
        case .audiobooks: { [self] in open(.audiobooks) }
        case .coverFlow: { [self] in open(.browse(.coverFlow)) }
        case .genres: { [self] in open(.browse(.genres)) }
        case .composers: { [self] in open(.browse(.composers)) }
        case .compilations: { [self] in open(.browse(.compilations)) }
        case .search: { [self] in openSearch() }
        case .videos: { [self] in open(.media(.videos([]))); media.videos.refresh() }
        case .photos: { [self] in open(.media(.photos)); media.photos.refresh() }
        case .appleMusic: { [self] in open(.appleMusic); Task { await loadAppleMusic() } }
        case .spotify: { [self] in open(.spotify); Task { await account.loadPlaylists() } }
        case .source: { [self] in open(.source) }
        case .extras, .clocks, .calendars, .alarms, .games, .notes, .screenLock, .stopwatch, .voiceMemos: { [self] in openExtra(item) }
        case .settings: { [self] in open(.settings) }
        // With nothing to shuffle, Music says how to add songs.
        case .shuffleSongs: { [self] in if library.songs.isEmpty { open(.music) } else { playFiles(library.songs, shuffled: .songs) } }
        case .nowPlaying: { [self] in open(.nowPlaying) }
        }
        return Row(title: item.title, opens: item != .shuffleSongs, action: action)
    }

    /// Text shown under a short or empty list.
    var note: String? {
        switch path.screen {
        case .music where library.isEmpty:
            library.isScanning ? "Reading your music…" : library.folders.isEmpty ? "Choose a folder of songs to play them here." : "No songs found in your folder."
        case .audiobooks where library.books.isEmpty: "The .m4b files in your music folder appear here."
        case .audiobook(let book) where files.chapterList.of[book] == nil: "Loading…"
        case .playlists: music.isLoading || account.playlistsLoad.isLoading ? "Loading…" : nil
        case .appleMusic where music.isDenied: Self.allow("Music")
        case .appleMusic where !music.isRunning: "Open the Music app to see your playlists here."
        case .appleMusic: music.problem ?? (music.isLoading ? "Loading…" : music.playlists.isEmpty ? "No songs in Music yet." : nil)
        case .applePlaylist: music.problem ?? (music.isLoading ? "Loading…" : music.songs.isEmpty ? "This playlist is empty." : nil)
        case .spotify where account.state == .expired: "Your Spotify login ended."
        case .spotify where account.state != .connected: "Spotify already works as a remote. Connect it to browse playlists too."
        case .spotify: account.playlistsLoad.problem ?? (account.playlistsLoad.isLoading ? "Loading…" : nil)
        case .liked, .playlist:
            account.songsLoad.problem ?? (account.songsLoad.isLoading ? "Loading…" : account.songs.isEmpty ? "Spotify only lists songs from playlists you made." : nil)
        case .extra(let extra): note(for: extra)
        case .media(let screen): note(for: screen)
        case .source where choice == .auto: "Follows whichever app is playing."
        case .browse(let screen): note(for: screen)
        default: nil
        }
    }
}
