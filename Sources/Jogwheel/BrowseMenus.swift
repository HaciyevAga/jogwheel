import Foundation

/// The iPod's other ways to browse the user's own files. Each is a `Screen` too, as `.browse(…)`.
nonisolated enum Browse: Hashable, Sendable {
    case genres, composers, compilations, musicMenu
    /// What a part of the library has: its artists, its albums, the songs of one of those albums, or all of its songs.
    case artists(Part), albums(Part), album(String, in: Part), songs(Part)

    var title: String {
        switch self {
        case .genres: "Genres"
        case .composers: "Composers"
        case .compilations: "Compilations"
        case .musicMenu: "Music Menu"
        case .artists(let part), .albums(let part), .songs(let part): part.title
        case .album(let name, _): name
        }
    }

    /// Rows on one screen.
    var fits: Int {
        switch self {
        case .compilations, .albums: 4
        default: 8
        }
    }
}

extension PlayerModel {
    func rows(for screen: Browse) -> [Row] {
        switch screen {
        case .genres: library.lists.genres.map { link($0, .browse(.artists(Part(genre: $0)))) }
        case .composers: library.lists.composers.map { link($0, .browse(.albums(Part(composer: $0)))) }
        case .compilations: library.lists.compilations.map { albumRow($0, .album($0.name, by: nil), counts: true) }
        case .artists(let part):
            [allSongs(part, icon: nil)] + library.artists(in: part).map { artist in
                var narrower = part
                narrower.artist = artist
                return link(artist, .browse(.albums(narrower)))
            }
        case .albums(let part): [allSongs(part)] + library.albums(in: part).map { albumRow($0, .browse(.album($0.name, in: part)), counts: part.artist != nil) }
        case .album(let name, let part): songRows(Album(name: name, songs: library.songs(in: part).filter { $0.album == name }).songs, showArtist: false)
        case .songs(let part): songRows(library.songs(in: part), showArtist: part.artist == nil)
        case .musicMenu:
            MainItem.ofMusic.map { item in Row(title: item.title, detail: musicMenu.contains(item) ? "✓" : "") { [self] in musicMenu.formSymmetricDifference([item]) } }
                + [Row(title: "Reset Menu") { [self] in
                    musicMenu = MainItem.standardOfMusic
                    // Forgotten rather than saved, so that items of later versions can appear.
                    UserDefaults.standard.removeObject(forKey: "musicMenu")
                    show("The Music menu is back to normal.")
                }]
        }
    }

    /// Text shown under a short or empty list.
    func note(for screen: Browse) -> String? {
        switch screen {
        case .genres where library.lists.genres.isEmpty: library.isScanning ? "Reading your music…" : "Your songs don't name a genre."
        case .composers where library.lists.composers.isEmpty: library.isScanning ? "Reading your music…" : "Your songs don't name a composer."
        case .compilations where library.lists.compilations.isEmpty: "Albums by various artists appear here."
        default: nil
        }
    }

    /// A row's name, in the long lists sorted by name. Spinning the wheel fast shows its first letter.
    func name(at row: Int, on screen: Browse) -> String? {
        let names: [String]
        switch screen {
        case .genres: names = library.lists.genres
        case .composers: names = library.lists.composers
        case .compilations: names = library.lists.compilations.map(\.name)
        case .songs(let part): names = library.songs(in: part).map(\.title)
        default: return nil
        }
        return names.indices.contains(row) ? names[row] : nil
    }

    // MARK: Rows

    func link(_ title: String, _ screen: Screen, detail: String = "", plays: Playable? = nil) -> Row {
        Row(title: title, detail: detail, opens: true, plays: plays) { [self] in open(screen) }
    }

    /// Stands above the albums or artists of a part of the library. Among albums it needs a symbol, to be as tall as they are.
    func allSongs(_ part: Part, icon: String? = "music.note.list") -> Row {
        Row(title: "All Songs", opens: true, plays: .files(library.songs(in: part)), icon: icon) { [self] in open(.browse(.songs(part))) }
    }

    /// Names the artist, or counts the songs where the artist is clear.
    func albumRow(_ album: Album, _ screen: Screen, counts: Bool = false) -> Row {
        let count = album.songs.count
        return Row(title: album.name, detail: !counts ? album.artist : count == 1 ? "1 Song" : "\(count) Songs", opens: true,
                   plays: .files(album.songs), cover: album.songs.first) { [self] in open(screen) }
    }

    func songRows(_ tracks: [Track], showArtist: Bool) -> [Row] {
        tracks.enumerated().map { i, song in Row(title: song.title, detail: showArtist ? song.artist : clock(song.duration)) { [self] in playFiles(tracks, at: i) } }
    }
}
