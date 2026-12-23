import Foundation
import Observation

/// The On-The-Go playlist, and the playlists saved from it. They hold paths rather than songs, so they survive a rescan,
/// and a song whose drive is unplugged comes back with the drive.
@Observable final class OnTheGo {
    struct Saved: Codable, Hashable { var name: String; var songs: [String] }
    private struct Contents: Codable { var songs: [String] = []; var saved: [Saved] = [] }

    private var contents = Contents()
    @ObservationIgnored private let file: URL
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }

    init(file: URL = .applicationSupportDirectory.appending(path: "Jogwheel/playlists.json")) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { return }
        if let read = try? JSONDecoder().decode(Contents.self, from: data) { contents = read }
        // Kept, or the next song added would overwrite playlists that someone may still rescue.
        else { try? FileManager.default.moveItem(at: file, to: file.appendingPathExtension("unreadable")) }
    }

    var songs: [String] { contents.songs }
    var saved: [Saved] { contents.saved }
    func songs(of name: String) -> [String] { saved.first { $0.name == name }?.songs ?? [] }

    func add(_ tracks: [Track]) { change { $0.songs += tracks.map(\.path) } }
    func remove(at place: Int) { change { $0.songs.remove(at: place) } }
    func clear() { change { $0.songs = [] } }
    func delete(_ name: String) { change { $0.saved.removeAll { $0.name == name } } }

    /// Names it "New Playlist 1", or the next free number, and starts over.
    func save() -> String {
        let taken = Set(saved.map(\.name)), name = (1...).lazy.map { "New Playlist \($0)" }.first { !taken.contains($0) }!
        change { $0.saved.append(Saved(name: name, songs: $0.songs)); $0.songs = [] }
        return name
    }

    private func change(_ edit: (inout Contents) -> Void) {
        edit(&contents)
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(contents).write(to: file, options: .atomic)
        } catch { onProblem("Your playlists couldn't be saved: \(error.localizedDescription)") }
    }
}

extension PlayerModel {
    /// The user's own playlists, at the top of the list of all playlists.
    var ownPlaylists: [Row] {
        guard !library.songs.isEmpty else { return [] }
        return [link("My Files", .songs, plays: .files(library.songs)), playlist("On-The-Go", .browse(.onTheGo), onTheGo.songs)]
            + onTheGo.saved.map { saved in playlist(saved.name, .browse(.saved(saved.name)), saved.songs, delete: true) }
    }

    private func playlist(_ name: String, _ screen: Screen, _ paths: [String], delete: Bool = false) -> Row {
        let songs = library.songs(at: paths)
        var row = link(name, screen, plays: songs.isEmpty ? nil : .files(songs))
        guard delete else { return row }
        // On the iPod, saved playlists are deleted in iTunes. Here this is the only place.
        row.more = { [self] in
            commands(for: songs) + [Row(title: "Delete Playlist") { [self] in
                ask("Delete \(name)?", "Delete") { [self] in onTheGo.delete(name); path.move(by: 0, of: rows.count) }
            }]
        }
        return row
    }

    /// The songs, then what can be done with all of them.
    var onTheGoRows: [Row] {
        // A song that is missing right now keeps its place in the playlist, so rows and places can differ.
        let found = onTheGo.songs.enumerated().compactMap { place, path in library.lists.byPath[path].map { (place, song: $0) } }
        guard !found.isEmpty else { return [] }
        var rows = songRows(found.map(\.song), showArtist: true)
        for (row, entry) in found.enumerated() {
            rows[row].more = { [self] in
                [Row(title: "Remove from On-The-Go") { [self] in onTheGo.remove(at: entry.0); path.move(by: 0, of: self.rows.count) }] + browseCommands(for: entry.song)
            }
        }
        return rows + [
            Row(title: "Save Playlist") { [self] in let name = onTheGo.save(); press(.menu); show("Saved as \(name).") },
            Row(title: "Clear Playlist") { [self] in ask("Clear On-The-Go?", "Clear") { [self] in onTheGo.clear(); path.move(by: 0, of: 0) } },
        ]
    }

    // MARK: Keeping the centre button pressed

    /// What a menu of additional commands offers for songs, an album or a playlist.
    func commands(for songs: [Track]) -> [Row] {
        songs.isEmpty ? [] : [Row(title: "Add to On-The-Go") { [self] in
            onTheGo.add(songs)
            show(songs.count == 1 ? "Added to On-The-Go." : "Added \(songs.count) songs to On-The-Go.")
        }]
    }
    func commands(for song: Track) -> [Row] { commands(for: [song]) + browseCommands(for: song) }

    private func browseCommands(for song: Track) -> [Row] {
        [("Browse Album", Screen.album(song.album, by: nil)), ("Browse Artist", .browse(.songs(Part(artist: song.artist))))]
            .filter { path.screen != $1 }.map { title, screen in Row(title: title) { [self] in open(screen) } }
    }

    /// Opens the menu for what is highlighted, or for the song on Now Playing. False when there is nothing to offer.
    func openCommands() -> Bool {
        guard popup == nil else { return false }
        var rows: [Row] = []
        if path.screen != .nowPlaying { rows = highlighted?.more?() ?? [] }
        else if case .file(let path) = nowPlaying?.artwork, let song = library.lists.byPath[path] { rows = commands(for: song) }
        guard !rows.isEmpty else { return false }
        popup = Popup(rows: rows + [cancel])
        return true
    }

    /// Asks before something that can't be undone.
    func ask(_ question: String, _ answer: String, _ action: @escaping () -> Void) { popup = Popup(title: question, rows: [Row(title: answer, action: action), cancel]) }
    private var cancel: Row { Row(title: "Cancel") {} }
}
