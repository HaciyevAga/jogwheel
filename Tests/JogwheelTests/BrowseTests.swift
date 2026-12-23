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

/// Keeping the centre button pressed, and the playlist it fills.
@Suite struct OnTheGoTests {
    let file = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())/playlists.json")
    let songs = [track("Compass", 1), track("Undertow", 2), track("Knots", by: "Pilots", on: "North")]
    func model() -> PlayerModel {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"), onTheGo: OnTheGo(file: file))
        model.library.show(songs)
        return model
    }
    func titles(_ model: PlayerModel) -> [String]? { model.popup?.rows.map(\.title) }
    func choose(_ title: String, in model: PlayerModel) throws {
        #expect(model.hold(.select))
        model.turn(try #require(titles(model)?.firstIndex(of: title)))
        model.press(.select)
    }

    @Test func songsAndAlbumsCanBeAdded() throws {
        let model = model()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        model.open(.songs); model.move(to: 2)
        #expect(model.hold(.select) && titles(model) == ["Add to On-The-Go", "Browse Album", "Browse Artist", "Cancel"])
        #expect(!model.hold(.select))  // the button is still down, but the menu is open already
        model.turn(1); #expect(model.popup?.selected == 1 && model.path.selected == 2)  // the wheel moves in the menu, not behind it
        model.press(.menu); #expect(model.popup == nil && model.path.screen == .songs)
        try choose("Add to On-The-Go", in: model)
        model.open(.albums); try choose("Add to On-The-Go", in: model)
        model.open(.artists); try choose("Add to On-The-Go", in: model)
        #expect(model.popup == nil && model.onTheGo.songs == [songs[1], songs[0], songs[1], songs[0], songs[1]].map(\.path))
        // Remembered, and shown with the user's other playlists.
        let next = self.model()
        next.open(.playlists)
        #expect(next.rows.prefix(2).map(\.title) == ["My Files", "On-The-Go"])
        next.move(to: 1); next.press(.select)
        #expect(next.rows.map(\.title) == ["Undertow", "Compass", "Undertow", "Compass", "Undertow", "Save Playlist", "Clear Playlist"])
        #expect(next.rows[0].detail == "Mara")
    }
    @Test func oneSongCanBeRemovedAndTheOthersStay() throws {
        let model = model()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let gone = track("On a drive that is unplugged")
        model.onTheGo.add([songs[0], gone, songs[1], songs[0]])
        model.open(.browse(.onTheGo)); model.move(to: 2)  // the second Compass; the missing song has no row
        try choose("Remove from On-The-Go", in: model)
        #expect(model.onTheGo.songs == [songs[0], gone, songs[1]].map(\.path))
        model.library.show([])
        #expect(model.rows.isEmpty && model.note?.contains("right now") == true)
    }
    @Test func savingNamesItAndStartsOver() throws {
        let model = model()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        model.open(.playlists)
        for _ in 1...2 {
            model.onTheGo.add([songs[2]])
            model.open(.browse(.onTheGo))
            model.rows.first { $0.title == "Save Playlist" }!.action()
            #expect(model.path.screen == .playlists && model.onTheGo.songs.isEmpty)
        }
        #expect(model.rows.map(\.title).starts(with: ["My Files", "On-The-Go", "New Playlist 1", "New Playlist 2"]))
        model.move(to: 2)
        #expect(model.highlighted?.plays == .files([songs[2]]))
        // Saved playlists can't lose single songs, as on the iPod, but they can be deleted.
        model.press(.select); #expect(model.hold(.select) && titles(model)?.contains("Remove from On-The-Go") == false)
        model.press(.menu); model.press(.menu)
        try choose("Delete Playlist", in: model)
        #expect(model.popup?.title == "Delete New Playlist 1?")
        model.press(.select)
        #expect(model.onTheGo.saved.map(\.name) == ["New Playlist 2"] && model.path.screen == .playlists)
        model.onTheGo.add(songs); #expect(model.onTheGo.save() == "New Playlist 1")
    }
    @Test func clearingAsksFirst() {
        let model = model()
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        model.onTheGo.add(songs)
        model.open(.browse(.onTheGo)); model.move(to: 99)
        model.press(.select); model.turn(1); model.press(.select)  // Cancel
        #expect(model.onTheGo.songs.count == 3)
        model.press(.select); model.press(.select)
        #expect(model.onTheGo.songs.isEmpty && model.rows.isEmpty && model.note?.contains("Add to On-The-Go") == true)
    }
    @Test func browsingLeadsToTheAlbumOrArtist() throws {
        let model = model()
        model.open(.songs); model.move(to: 1)
        try choose("Browse Album", in: model)
        #expect(model.path.screen == .album("North", by: nil))
        #expect(model.hold(.select) && titles(model)?.contains("Browse Album") == false)  // already there
        model.press(.menu)
        try choose("Browse Artist", in: model)
        #expect(model.path.screen.title == "Pilots" && model.rows.map(\.title) == ["Knots"])
    }
    @Test func nothingToOfferMeansNoMenu() {
        let model = model()
        #expect(!model.hold(.select))
        model.system.accept(SystemReport(app: "browser", playing: true, title: "T", artist: "", album: "", duration: 200, elapsed: 50, age: 0))
        model.open(.nowPlaying); #expect(!model.hold(.select) && model.popup == nil)
        model.open(.songs); model.isLocked = true; #expect(!model.hold(.select))
    }
    @Test func holdingMenuClosesTheMenuToo() {
        let model = model()
        model.open(.songs)
        #expect(model.hold(.select) && !model.hold(.next) && model.popup != nil)
        #expect(model.hold(.menu) && model.popup == nil && model.path.screen == .main)
    }
    @Test func anUnreadableFileIsKept() throws {
        let folder = file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not a playlist".utf8).write(to: file)
        let playlists = OnTheGo(file: file)
        playlists.add(songs)
        #expect(try String(contentsOf: file.appendingPathExtension("unreadable"), encoding: .utf8) == "not a playlist")
        #expect(OnTheGo(file: file).songs.count == 3)
    }
}

@Suite struct SearchTests {
    func model() -> PlayerModel {
        let model = PlayerModel(onTheGo: OnTheGo(file: FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID()).json")))
        model.library.show([track("Ağ gəmi", by: "Dəniz", on: "Xəzər"), track("Low", by: "Lowell", on: "Below"), track("Slow Boat", by: "Mara", on: "Salt"), track("ISIQ", by: "Mara", on: "Salt")])
        return model
    }
    func letters(_ model: PlayerModel) -> [String] { model.library.lists.search.letters }
    func pick(_ letter: String, in model: PlayerModel) { model.turn(letters(model).firstIndex(of: letter)! - model.search.letter); model.press(.select) }
    func key(_ characters: String, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)!
    }
    func key(_ special: NSEvent.SpecialKey) -> NSEvent { key(String(special.unicodeScalar)) }
    func find(_ text: String, in model: PlayerModel) -> [String] { model.openSearch(); model.search.add(text); return model.rows.dropFirst().map(\.title) }

    @Test func theWheelPicksLettersAndResultsAppearAtOnce() {
        let model = model()
        model.open(.music); model.openSearch()
        #expect(model.isTyping && model.rows.count == 1 && model.title == "Search")
        pick("l", in: model)
        #expect(model.title == "Search Results: 5" && model.path.selected == 0)
        pick("o", in: model); pick("w", in: model)
        #expect(model.rows.map(\.title) == ["Search", "Lowell", "Below", "Low", "Slow Boat"])  // artists, albums, songs
        #expect(model.rows.map(\.detail) == ["Results for: low", "1 Album", "1 Song", "Lowell", "Mara"])
        model.press(.next); pick("b", in: model); #expect(model.rows.map(\.title) == ["Search", "Slow Boat"])  // Next is a space
        model.press(.previous); #expect(model.hold(.previous)); #expect(model.search.text == "low")  // Previous deletes, also when kept pressed
        // Menu closes the bar. Now the wheel moves through the results.
        model.press(.menu); #expect(!model.isTyping && model.path.selected == 1)
        model.turn(-1); model.press(.select); #expect(model.isTyping && model.search.text == "low")  // back to typing
        model.press(.menu); model.press(.select); #expect(model.path.screen == .artist("Lowell"))
        model.press(.menu); #expect(model.path.screen == .browse(.search) && !model.isTyping && model.path.selected == 1)
        model.press(.menu); #expect(model.path.screen == .music)
        model.openSearch(); #expect(model.search.text.isEmpty)
        model.press(.menu); #expect(model.path.screen == .music)  // nothing typed, nothing to show
    }
    @Test func capitalsAndAccentsDontMatter() {
        let model = model()
        #expect(find("AG", in: model) == ["Ağ gəmi"] && find("isiq", in: model) == ["ISIQ"] && find("ısıq", in: model) == ["ISIQ"])
        #expect(find("xəz", in: model) == ["Xəzər"] && find("zzz", in: model).isEmpty && model.note != nil)
        #expect(letters(model).contains("ə") && letters(model).first == "a" && letters(model).last == "9")  // the wheel can write what the library uses
    }
    @Test func savedPlaylistsAreFound() {
        let model = model()
        model.onTheGo.add([model.library.songs[0]]); _ = model.onTheGo.save()
        #expect(find("playlist", in: model) == ["New Playlist 1"] && model.rows[1].detail == "1 Song" && model.rows[1].plays != nil)
    }
    @Test func theKeyboardTypes() {
        let model = model()
        #expect(!model.type(key("l")))  // only in Search
        model.openSearch()
        for letter in ["L", "o", "w", " ", "b"] { #expect(model.type(key(letter))) }
        #expect(model.search.text == "Low b" && model.rows.count == 2)
        #expect(model.type(key(.delete)) && model.type(key(.delete)) && model.search.text == "Low")
        #expect(!model.type(key("q", .command)) && !model.type(key("\u{1B}")) && !model.type(key(.leftArrow)))
        #expect(model.type(key(.carriageReturn)) && !model.isTyping && model.path.selected == 1)
        // In the results, these keys do what they do in any list, and a letter goes on typing.
        #expect(!model.type(key(.carriageReturn)) && !model.type(key(.downArrow)) && !model.type(key(" ")) && !model.type(key(.delete)))
        #expect(model.type(key("e")) && model.isTyping && model.search.text == "Lowe")
        model.isLocked = true; #expect(!model.type(key("l")))
    }
    @Test func aClickOpensAResultWhileTyping() {
        let model = model()
        _ = find("low", in: model)
        model.click(2); #expect(model.path.screen == .album("Below", by: nil))
    }
}
