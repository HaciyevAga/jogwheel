import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

/// A song that only exists in the list.
func track(_ title: String, by artist: String = "Mara", on album: String = "Low Tide", _ number: Int = 1) -> Track {
    Track(path: "/\(album)/\(title).mp3", modified: 0, title: title, artist: artist, album: album, number: number, duration: 1)
}

@Suite struct NameOrderTests {
    @Test func numbersAndSymbolsComeAfterZ() {
        let names = ["(Intro)", "zebra", "99 Red", "Əl", "abba", "7 Days", "", "Öz", "Привет"]
        #expect(byName(names, \.self).suffix(4).sorted() == ["", "(Intro)", "7 Days", "99 Red"])
        #expect(Array(byName(["10 a", "2 b", "b", "A"], \.self)) == ["A", "b", "2 b", "10 a"])
    }
    @Test func everyListFollowsIt() {
        let model = PlayerModel()
        model.library.show([track("1999", by: "2Pac", on: "300"), track("Zoo", by: "Zara", on: "Zed"), track("Ant", by: "Abba", on: "Arrival")])
        #expect(model.library.songs.map(\.title) == ["Ant", "Zoo", "1999"])
        #expect(model.library.artists == ["Abba", "Zara", "2Pac"])
        #expect(model.library.albums.map(\.name) == ["Arrival", "Zed", "300"])
    }
}

@Suite struct GenreTests {
    func song(_ title: String, _ artist: String, _ album: String, genre: String?, composer: String? = "") -> Track {
        var song = track(title, by: artist, on: album)
        (song.genre, song.composer) = (genre, composer)
        return song
    }
    func model() -> PlayerModel {
        let model = PlayerModel()
        model.library.show([song("Aria", "Glenn", "Bach", genre: "Classical", composer: "J. S. Bach"), song("Air", "Yo-Yo", "Bach", genre: "Classical", composer: "J. S. Bach"),
                            song("Drift", "Mara", "Salt", genre: "Pop"), song("Reel", "Mara", "Salt", genre: "Folk"), song("Loose", "Pilots", Album.unknown, genre: ""), song("Ends", "Mara", Album.unknown, genre: nil)])
        return model
    }
    func pick(_ title: String, in model: PlayerModel) throws { model.move(to: try #require(model.rows.firstIndex { $0.title == title })); model.press(.select) }

    @Test func aGenreLeadsToItsOwnSongsOnly() throws {
        let model = model()
        model.open(.browse(.genres))
        #expect(model.rows.map(\.title) == ["Classical", "Folk", "Pop"])
        try pick("Folk", in: model); #expect(model.path.screen.title == "Folk" && model.rows.map(\.title) == ["All Songs", "Mara"])
        try pick("Mara", in: model); #expect(model.rows.map(\.title) == ["All Songs", "Salt"] && model.rows.last?.detail == "1 Song")
        try pick("Salt", in: model); #expect(model.rows.map(\.title) == ["Reel"])  // the album's other song is pop
    }
    @Test func aComposerLeadsToAlbums() throws {
        let model = model()
        model.open(.browse(.composers))
        try pick("J. S. Bach", in: model); #expect(model.rows.map(\.title) == ["All Songs", "Bach"] && model.rows.last?.detail == Album.various)
        try pick("All Songs", in: model); #expect(model.rows.map(\.title) == ["Air", "Aria"])
    }
    @Test func onlyAlbumsByVariousArtistsAreCompilations() {
        let model = model()
        model.open(.browse(.compilations))
        #expect(model.rows.map(\.title) == ["Bach"])  // songs without an album don't count as one
    }
}

/// In this suite because it uses the same setting, and the suite's tests take turns.
extension MusicFolderTests {
    /// The library was saved by a version that didn't know genres and composers.
    @Test(.timeLimit(.minutes(1))) func oldLibrariesStayVisibleAndGetGenres() async throws {
        let box = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())"), music = box.appending(path: "Music"), cache = box.appending(path: "library.json")
        let before = UserDefaults.standard.object(forKey: "folders")
        defer { UserDefaults.standard.set(before, forKey: "folders"); try? FileManager.default.removeItem(at: box) }
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        let file = music.appending(path: "song.mp3")
        try taggedSong(genre: "Folk", composer: "Ravel").write(to: file)
        UserDefaults.standard.set([try music.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess])], forKey: "folders")
        // Exactly what version 0.2 wrote: no genre, no composer, and the date of a file that hasn't changed since.
        let real = try #require(AudioTags.scan([music], known: [:]).first)
        let old: [[String: Any]] = [["path": real.path, "modified": real.modified, "title": "Kept", "artist": "Mara", "album": "Salt", "number": 1, "duration": 1.0]]
        try JSONSerialization.data(withJSONObject: old).write(to: cache)

        let library = MusicLibrary(cache: cache)
        #expect(library.restore() == 0)
        #expect(library.isScanning && library.songs.map(\.title) == ["Kept"])  // there while it reads
        while library.isScanning { #expect(!library.songs.isEmpty); try await Task.sleep(for: .milliseconds(5)) }
        #expect(library.lists.genres == ["Folk"] && library.lists.composers == ["Ravel"])

        // Once is enough: the next start keeps what was read, even for a file without a genre.
        var plain = try #require(library.songs.first)
        (plain.title, plain.genre) = ("From the cache", "")
        #expect(AudioTags.scan([music], known: [plain.path: plain]).map(\.title) == ["From the cache"])
        let next = MusicLibrary(cache: cache)
        #expect(next.restore() == 0 && next.lists.genres == ["Folk"])
        while next.isScanning { try await Task.sleep(for: .milliseconds(5)) }
    }

    /// A short silent MP3 with ID3 tags.
    func taggedSong(genre: String, composer: String) -> Data {
        func bytes(_ size: Int, bits: Int) -> Data { Data([3, 2, 1, 0].map { place in UInt8((size >> (place * bits)) & ((1 << bits) - 1)) }) }
        var tags = Data()
        for (name, text) in [("TIT2", "Reel"), ("TPE1", "Mara"), ("TCON", genre), ("TCOM", composer)] {
            tags += Data(name.utf8) + bytes(text.utf8.count + 1, bits: 8)
            tags += Data([0, 0, 0]) + Data(text.utf8)
        }
        var file = Data("ID3".utf8) + Data([3, 0, 0]) + bytes(tags.count, bits: 7)
        file += tags
        // MPEG-1 layer III, 128 kbit/s, 44.1 kHz: 417 bytes a frame.
        for _ in 0..<40 { file += Data([0xFF, 0xFB, 0x90, 0xC0]) + Data(count: 413) }
        return file
    }
}

@Suite struct MusicMenuTests {
    @Test func itemsCanBePickedAndReset() {
        func forget() { UserDefaults.standard.removeObject(forKey: "musicMenu") }
        forget()
        defer { forget() }
        let model = PlayerModel()
        func music(_ model: PlayerModel) -> [String] { model.library.show([track("Drift")]); model.open(.music); return model.rows.map(\.title) }
        let usual = music(model)
        #expect(!usual.contains("Compilations") && usual.last == "Add Music…")
        model.open(.settings)
        model.rows.first { $0.title == "Music Menu" }!.action()
        #expect(model.rows.last?.title == "Reset Menu")
        for title in ["Compilations", "Songs"] { model.rows.first { $0.title == title }!.action() }
        #expect(model.rows.filter { $0.detail == "✓" }.map(\.title).contains("Compilations"))
        #expect(music(PlayerModel()) == usual.flatMap { $0 == "Songs" ? ["Compilations"] : [$0] })  // remembered, in the usual order
        model.open(.browse(.musicMenu))
        model.rows.last!.action()
        #expect(music(model) == usual && UserDefaults.standard.object(forKey: "musicMenu") == nil)
    }
}
