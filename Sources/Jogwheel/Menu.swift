import Foundation

nonisolated enum Screen: Hashable, Sendable {
    case main, nowPlaying, music, playlists, artists, artist(String), albums, album(String, by: String?), songs
    case appleMusic, applePlaylist(id: String, name: String)
    case spotify, liked, playlist(id: String, name: String, uri: String), source, settings, about, color, mainMenu
    case extra(Extra)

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
        case .about: "About"
        case .color: "Color"
        case .mainMenu: "Main Menu"
        case .extra(let extra): extra.title
        }
    }

    /// Rows on one screen. Those with covers are taller.
    var fits: Int {
        switch self {
        case .albums, .artist: 4
        case .extra(let extra): extra.fits
        default: 8
        }
    }
}

/// What the main menu can show, in this order. The user picks in Settings > Main Menu.
nonisolated enum MainItem: String, CaseIterable, Sendable {
    case music, playlists, artists, albums, songs, appleMusic, spotify, source, extras, clocks, calendars, alarms, games, screenLock, stopwatch, voiceMemos, settings, shuffleSongs, nowPlaying
    static let standard: Set = [music, playlists, source, extras, settings, shuffleSongs, nowPlaying]

    var title: String {
        switch self {
        case .music: "Music"
        case .playlists: "Playlists"
        case .artists: "Artists"
        case .albums: "Albums"
        case .songs: "Songs"
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .source: "Source"
        case .extras: "Extras"
        case .clocks: "Clocks"
        case .calendars: "Calendars"
        case .alarms: "Alarms"
        case .games: "Games"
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
    /// The song whose cover stands beside this row. Such a row shows its detail below the title.
    var cover: Track?
    var action: () -> Void
}

/// Where the user is in the menus. Going back returns to the row they left.
nonisolated struct MenuPath: Equatable, Sendable {
    private struct Place: Equatable { var row = 0, top = 0 }

    private(set) var stack: [Screen] = [.main]
    private var places = [Place()]
    var screen: Screen { stack.last! }
    var selected: Int { places.last!.row }
    var fits: Int { screen.fits }

    mutating func open(_ screen: Screen) { stack.append(screen); places.append(Place()) }
    mutating func back() { if stack.count > 1 { stack.removeLast(); places.removeLast() } }
    mutating func home() { stack = [stack[0]]; places = [places[0]] }
    mutating func move(by steps: Int, of count: Int) { select(selected + steps, of: count) }

    /// The list only scrolls once the selection reaches the first or last row on the screen.
    mutating func select(_ row: Int, of count: Int) {
        let row = max(0, min(row, count - 1)), top = places.last!.top
        places[places.count - 1] = Place(row: row, top: max(row - fits + 1, min(top, row)))
    }

    /// Rows that arrive above the selected one push it down, so that the same row stays selected. An untouched list stays at its top.
    mutating func insert(_ count: Int, at row: Int, in screen: Screen) {
        for i in stack.indices where stack[i] == screen && places[i].row > 0 && places[i].row >= row {
            places[i] = Place(row: max(0, places[i].row + count), top: max(0, places[i].top + count))
        }
    }

    /// First row to draw. A list that got shorter leaves no gap below it.
    func top(of count: Int) -> Int { max(0, min(places.last!.top, count - fits)) }
}
