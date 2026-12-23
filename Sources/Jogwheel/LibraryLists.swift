import Foundation

/// Sorted by name. Names that begin with a number or symbol come after Z, as on the iPod.
nonisolated func byName<T>(_ items: some Sequence<T>, _ name: (T) -> String) -> [T] {
    let sorted = items.map { (item: $0, name: name($0)) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    func isLetter(_ entry: (item: T, name: String)) -> Bool { entry.name.first?.isLetter == true }
    return (sorted.filter(isLetter) + sorted.filter { !isLetter($0) }).map(\.item)
}

/// A part of the library. Whatever isn't set doesn't matter.
nonisolated struct Part: Hashable, Sendable {
    var artist: String?

    func has(_ song: Track) -> Bool {
        artist == nil || song.artist == artist
    }
}

extension MusicLibrary {
    /// Sorted by title, like the list of all songs.
    func songs(in part: Part) -> [Track] { songs.filter(part.has) }
}
