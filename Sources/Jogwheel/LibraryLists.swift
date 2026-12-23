import Foundation

/// Sorted by name. Names that begin with a number or symbol come after Z, as on the iPod.
nonisolated func byName<T>(_ items: some Sequence<T>, _ name: (T) -> String) -> [T] {
    let sorted = items.map { (item: $0, name: name($0)) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    func isLetter(_ entry: (item: T, name: String)) -> Bool { entry.name.first?.isLetter == true }
    return (sorted.filter(isLetter) + sorted.filter { !isLetter($0) }).map(\.item)
}

/// A part of the library. Whatever isn't set doesn't matter.
nonisolated struct Part: Hashable, Sendable {
    var genre: String?
    var composer: String?
    var artist: String?

    func has(_ song: Track) -> Bool {
        (artist == nil || song.artist == artist) && (genre == nil || song.genre == genre) && (composer == nil || song.composer == composer)
    }
    /// The narrowest thing it names.
    var title: String { artist ?? composer ?? genre ?? "Songs" }
}

/// Lists made once per scan, because sorting them takes too long to do while the wheel turns.
nonisolated struct LibraryLists: Sendable {
    // ponytail: a few ID3v2.4 files store a genre as a bare number, which macOS leaves as it is. Add the table of names if people meet it.
    private(set) var genres: [String] = []
    /// All albums in the order of Cover Flow: by artist, and each artist's by name.
    private(set) var byArtist: [Album] = []
    private(set) var composers: [String] = []
    /// Albums by various artists. Songs without an album don't make one together.
    private(set) var compilations: [Album] = []
    private(set) var byPath: [String: Track] = [:]
    /// How many albums each artist is on.
    private(set) var albumCount: [String: Int] = [:]
    private(set) var search = SearchIndex()

    init() {}
    init(_ songs: [Track], _ artists: [String], _ albums: [Album]) {
        func names(_ tag: (Track) -> String?) -> [String] { byName(Set(songs.compactMap(tag)).subtracting([""]), \.self) }
        let place = Dictionary(uniqueKeysWithValues: byName(Set(albums.map(\.artist)), \.self).enumerated().map { ($1, $0) })
        byArtist = albums.enumerated().sorted { (place[$0.element.artist]!, $0.offset) < (place[$1.element.artist]!, $1.offset) }.map(\.element)
        genres = names(\.genre)
        composers = names(\.composer)
        byPath = Dictionary(songs.map { ($0.path, $0) }) { first, _ in first }
        albumCount = Dictionary(grouping: songs, by: \.artist).mapValues { Set($0.map(\.album)).count }
        search = SearchIndex(songs: songs, artists: artists, albums: albums)
        compilations = albums.filter { $0.artist == Album.various && $0.name != Album.unknown }
    }
}

extension MusicLibrary {
    /// Sorted by title, like the list of all songs.
    func songs(in part: Part) -> [Track] { songs.filter(part.has) }
    func songs(at paths: [String]) -> [Track] { paths.compactMap { lists.byPath[$0] } }
    func albums(in part: Part) -> [Album] { Album.all(in: songs(in: part)) }
    func artists(in part: Part) -> [String] { byName(Set(songs(in: part).map(\.artist)), \.self) }
}
