import Foundation

nonisolated enum Screen: Hashable, Sendable {
    case main, nowPlaying, music, playlists, artists, artist(String), albums, album(String, by: String?), songs
    case appleMusic, applePlaylist(id: String, name: String)
    case spotify, liked, playlist(id: String, name: String, uri: String), source, settings, settingsGroup(SettingsGroup), about, player, color, mainMenu
    case extra(Extra)
    case equalizer, volumeLimit, audiobooks, audiobook(Track), bookSpeed
    case browse(Browse)
    case media(Media)

    var title: String {
        switch self {
        case .main: "Jogwheel"
        case .nowPlaying: "Now Playing"
        case .music: "Music"
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .artist(let name): name
        case .album(let name, _): name
        case .appleMusic: "Apple Music"
        case .applePlaylist(_, let name): name
        case .spotify: "Spotify"
        case .liked: "Liked Songs"
        case .playlist(_, let name, _): name
        case .source: "Source"
        case .settings: "Settings"
        case .settingsGroup(let group): group.title
        case .about: "About"
        case .player: "Player"
        case .color: "Color"
        case .mainMenu: "Main Menu"
        case .extra(let extra): extra.title
        case .equalizer: "EQ"
        case .volumeLimit: "Volume Limit"
        case .audiobooks, .bookSpeed: "Audiobooks"
        case .audiobook(let book): book.title
        case .browse(let screen): screen.title
        case .media(let screen): screen.title
        }
    }

    /// Without a title above it.
    var isFullScreen: Bool { if case .media(let screen) = self { screen.isFullScreen } else { false } }

    /// Made for a wide screen.
    var isWide: Bool { self == .media(.video) || self == .media(.camera) || self == .extra(.solitaire) }

    /// Rows on the classic's screen. Those with covers are taller.
    var fits: Int {
        switch self {
        case .albums, .artist: 4
        case .extra(let extra): extra.fits
        case .browse(let screen): screen.fits
        case .media(let screen): screen.fits
        default: 8
        }
    }
    /// More than one only for thumbnails.
    var columns: Int { if case .media(let screen) = self { screen.columns } else { 1 } }
}

/// What the main menu can show, in this order. The user picks in Settings > Main Menu.
nonisolated enum MainItem: String, CaseIterable, Sendable {
    case music, coverFlow, playlists, artists, albums, songs, genres, composers, compilations, audiobooks, search, videos, photos, videoCamera, appleMusic, spotify, source
    case extras, clocks, calendars, alarms, games, notes, screenLock, stopwatch, voiceMemos, settings, shuffleSongs, nowPlaying
    /// As many as fit without scrolling. Source is in Settings.
    /// Only the Tall has a Video Camera, and room for one more.
    static let standard: Set = [music, playlists, videos, photos, videoCamera, extras, settings, shuffleSongs, nowPlaying]
    /// The user's main menu, with the standard items that didn't exist yet when it was saved. Otherwise a new version would hide what it adds.
    static var savedMenu: Set<Self> {
        guard let saved = UserDefaults.standard.stringArray(forKey: "mainMenu") else { return standard }
        // Up to 0.3 this wasn't saved. These are the items of 0.1 and 0.2.
        let offered = UserDefaults.standard.stringArray(forKey: "mainMenuOffered")
            ?? ["music", "playlists", "artists", "albums", "songs", "appleMusic", "spotify", "source", "settings", "shuffleSongs", "nowPlaying"]
        return Set(saved.compactMap(Self.init)).union(standard.filter { !offered.contains($0.rawValue) })
    }
    /// What the Music menu can show, in the original's order. The user picks in Settings > Music Menu.
    static let ofMusic = [coverFlow, playlists, artists, albums, compilations, songs, genres, composers, audiobooks, search]
    static let standardOfMusic = Set(ofMusic).subtracting([compilations])

    var title: String {
        switch self {
        case .music: "Music"
        case .coverFlow: "Cover Flow"
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .audiobooks: "Audiobooks"
        case .genres: "Genres"
        case .composers: "Composers"
        case .compilations: "Compilations"
        case .search: "Search"
        case .videos: "Videos"
        case .photos: "Photos"
        case .videoCamera: "Video Camera"
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .source: "Source"
        case .extras: "Extras"
        case .clocks: "Clocks"
        case .calendars: "Calendars"
        case .alarms: "Alarms"
        case .games: "Games"
        case .notes: "Notes"
        case .screenLock: "Screen Lock"
        case .stopwatch: "Stopwatch"
        case .voiceMemos: "Voice Memos"
        case .settings: "Settings"
        case .shuffleSongs: "Shuffle Songs"
        case .nowPlaying: "Now Playing"
        }
    }
}

/// An album or playlist that can be played as a whole.
nonisolated enum Playable: Equatable, Sendable { case files([Track]), appleMusic(String), spotify(String) }

struct Row {
    var title: String
    var detail = ""
    var opens = false
    /// What Play starts while this row is highlighted. Without it, Play pauses and resumes.
    var plays: Playable?
    /// The song whose cover stands beside this row. Such a row is tall and shows its detail below the title.
    var cover: Track?
    /// A symbol in place of the cover.
    var icon: String?
    var isTall: Bool { cover != nil || icon != nil }
    /// What keeping the centre button pressed offers.
    var more: (() -> [Row])?
    var action: () -> Void
}

/// Where the user is in the menus. Going back returns to the row they left.
nonisolated struct MenuPath: Equatable, Sendable {
    private struct Place: Equatable { var row = 0, top = 0 }

    /// Of the player while it stands.
    var upright = ScreenLayout.classic {
        didSet { for i in places.indices where upright != oldValue { places[i] = place(at: places[i].row, on: stack[i], from: places[i].top) } }
    }
    /// The Tall lies on its side for these.
    var layout: ScreenLayout { upright.isTall && (isCoverFlow || screen.isWide) ? .side : upright }

    private(set) var stack: [Screen] = [.main]
    private var places = [Place()]
    var screen: Screen { stack.last! }
    var selected: Int { places.last!.row }
    var fits: Int { layout.fits(screen) }
    /// What the screen slides between. An album in Cover Flow turns around on the same page.
    var pages: [Screen] { stack.filter { if case .browse(.turned) = $0 { false } else { true } } }
    var isCoverFlow: Bool { pages.last == .browse(.coverFlow) }
    /// The selected row of a screen the user came through.
    func row(of screen: Screen) -> Int { stack.lastIndex(of: screen).map { places[$0].row } ?? 0 }

    mutating func open(_ screen: Screen) { stack.append(screen); places.append(Place()) }
    mutating func back() { if stack.count > 1 { stack.removeLast(); places.removeLast() } }
    mutating func home() { stack = [stack[0]]; places = [places[0]] }
    mutating func move(by steps: Int, of count: Int) { select(selected + steps, of: count) }

    /// The list only scrolls once the selection reaches the first or last row on the screen.
    mutating func select(_ row: Int, of count: Int) {
        places[places.count - 1] = place(at: max(0, min(row, count - 1)), on: screen, from: places.last!.top)
    }

    private func place(at row: Int, on screen: Screen, from top: Int) -> Place {
        let columns = layout.columns(screen), line = row - row % columns
        return Place(row: row, top: max(line - layout.fits(screen) + columns, min(top - top % columns, line)))
    }

    /// Rows that arrive above the selected one push it down, so that the same row stays selected. An untouched list stays at its top.
    mutating func insert(_ count: Int, at row: Int, in screen: Screen) {
        for i in stack.indices where stack[i] == screen && places[i].row > 0 && places[i].row >= row {
            places[i] = Place(row: max(0, places[i].row + count), top: max(0, places[i].top + count))
        }
    }

    /// First row to draw. A list that got shorter leaves no gap below it.
    func top(of count: Int) -> Int {
        let columns = layout.columns(screen)
        return max(0, min(places.last!.top, (count + columns - 1) / columns * columns - fits))
    }
}
