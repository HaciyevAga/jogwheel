import Foundation

nonisolated enum Screen: Hashable, Sendable {
    case main, nowPlaying, music, artists, artist(String), albums, album(String, by: String?), songs
    case appleMusic, applePlaylist(id: String, name: String)
    case spotify, liked, playlist(id: String, name: String, uri: String), source, settings, color

    var title: String {
        switch self {
        case .main: "Jogwheel"
        case .nowPlaying: "Now Playing"
        case .music: "My Music"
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
        case .color: "Color"
        }
    }
}

struct Row {
    var title: String
    var detail = ""
    var opens = false
    var action: () -> Void
}

/// Where the user is in the menus. Going back returns to the row they left.
nonisolated struct MenuPath: Equatable, Sendable {
    private(set) var stack: [Screen] = [.main]
    private var rows = [0]
    var screen: Screen { stack.last! }
    var selected: Int { rows.last! }

    mutating func open(_ screen: Screen) { stack.append(screen); rows.append(0) }
    mutating func back() { if stack.count > 1 { stack.removeLast(); rows.removeLast() } }
    mutating func home() { self = MenuPath() }
    mutating func select(_ row: Int, of count: Int) { rows[rows.count - 1] = max(0, min(row, count - 1)) }
    mutating func move(by steps: Int, of count: Int) { select(selected + steps, of: count) }

    /// First row to draw so that the selection stays visible.
    static func firstVisible(selected: Int, count: Int, fits: Int) -> Int {
        max(0, min(selected - fits / 2, count - fits))
    }
}
