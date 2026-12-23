import Foundation

/// The iPod's other ways to browse the user's own files. Each is a `Screen` too, as `.browse(…)`.
nonisolated enum Browse: Hashable, Sendable {
    case songs(Part)

    var title: String {
        switch self {
        case .songs(let part): part.artist ?? "Songs"
        }
    }

    /// Rows on one screen.
    var fits: Int { 8 }
}

extension PlayerModel {
    func rows(for screen: Browse) -> [Row] {
        switch screen {
        case .songs(let part): songRows(library.songs(in: part), showArtist: part.artist == nil)
        }
    }

    /// Stands above the albums of an artist.
    func allSongs(_ part: Part) -> Row {
        Row(title: "All Songs", opens: true, plays: .files(library.songs(in: part)), icon: "music.note.list") { [self] in open(.browse(.songs(part))) }
    }

    func songRows(_ tracks: [Track], showArtist: Bool) -> [Row] {
        tracks.enumerated().map { i, song in Row(title: song.title, detail: showArtist ? song.artist : clock(song.duration)) { [self] in playFiles(tracks, at: i) } }
    }
}
