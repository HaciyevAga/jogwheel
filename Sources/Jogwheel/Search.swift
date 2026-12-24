import Observation
import SwiftUI

/// What Search looks through: the names in the user's library, made ready once per scan.
nonisolated struct SearchIndex: Sendable {
    enum Found: Hashable, Sendable { case artist(String), album(Album), playlist(String), song(Track) }
    private struct Entry: Sendable { let key: String, found: Found }

    private var entries: [Entry] = []
    /// What the wheel can write: A to Z, the digits, and the other letters this library uses, such as Ə or Ж.
    private(set) var letters: [String] = Self.latin + Self.digits
    private static let latin = "abcdefghijklmnopqrstuvwxyz".map(String.init), digits = "0123456789".map(String.init)

    init() {}
    init(songs: [Track], artists: [String], albums: [Album]) {
        entries = artists.map { Entry(key: Self.plain($0), found: .artist($0)) } + albums.map { Entry(key: Self.plain($0.name), found: .album($0)) }
            + songs.map { Entry(key: Self.plain($0.title), found: .song($0)) }
        var others: Set<Character> = []
        for entry in entries { for letter in entry.key where letter.isLetter && !letter.isASCII { others.insert(letter) } }
        // Thousands of Chinese characters would be no use on a wheel. They can still be typed.
        if others.count <= 80 { letters = Self.latin + byName(others.map(String.init), \.self) + Self.digits }
    }

    /// Without capitals and accents, so that "o" finds "Ö". The dotless ı counts as an i.
    static func plain(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).replacing("ı", with: "i")
    }

    /// Everything whose name contains `text`: artists, albums, playlists, then songs.
    func find(_ text: String, playlists: [String]) -> [Found] {
        let wanted = Self.plain(text)
        guard !wanted.isEmpty else { return [] }
        let bytes = Array(wanted.utf8)
        var found = entries.filter { Self.contains($0.key, bytes) }.map(\.found)
        let lists = playlists.filter { Self.contains(Self.plain($0), bytes) }.map(Found.playlist)
        found.insert(contentsOf: lists, at: found.firstIndex { if case .song = $0 { true } else { false } } ?? found.count)
        return found
    }

    /// Compares bytes, because comparing characters took too long for a library of thousands of songs.
    private static func contains(_ text: String, _ wanted: [UInt8]) -> Bool {
        var text = text
        return text.withUTF8 { text in
            wanted.withUnsafeBytes { wanted in
                text.count >= wanted.count && memmem(text.baseAddress!, text.count, wanted.baseAddress!, wanted.count) != nil
            }
        }
    }
}

/// What the user is looking for.
@Observable final class Search {
    private(set) var text = ""
    /// While the bar with the letters is open, the wheel picks letters. Otherwise it moves through the results.
    var isTyping = false
    /// The letter the wheel is on.
    var letter = 0

    func begin() { (text, isTyping, letter) = ("", true, 0) }
    func add(_ letters: String) { text = String((text + letters).prefix(60)) }
    func delete() { text = String(text.dropLast()) }
}

extension PlayerModel {
    var isTyping: Bool { path.screen == .browse(.search) && search.isTyping && !extras.isCovering }

    func openSearch() { search.begin(); open(.browse(.search)) }

    /// The title bar counts the results.
    var title: String { path.screen == .browse(.search) && !search.text.isEmpty ? "Search Results: \(found.count)" : path.screen.title }

    // MARK: Results

    var found: [SearchIndex.Found] { library.lists.search.find(search.text, playlists: onTheGo.saved.map(\.name)) }

    var searchRows: [Row] {
        let again = Row(title: "Search", detail: search.text.isEmpty ? path.upright.isTall ? "Type to search" : "Type or turn the wheel" : "Results for: \(search.text)", icon: "magnifyingglass") { [self] in search.isTyping = true }
        let results = found, songs = results.compactMap { if case .song(let song) = $0 { song } else { nil } }, firstSong = results.count - songs.count
        return [again] + results.enumerated().map { i, found in
            switch found {
            case .artist(let name):
                let count = library.lists.albumCount[name] ?? 0
                var row = link(name, .artist(name), detail: count == 1 ? "1 Album" : "\(count) Albums", all: Part(artist: name))
                row.icon = "music.microphone"
                return row
            case .album(let album):
                var row = albumRow(album, .album(album.name, by: nil), counts: true)
                (row.cover, row.icon) = (nil, "square.stack")
                return row
            case .playlist(let name):
                let songs = library.songs(at: onTheGo.songs(of: name))
                var row = link(name, .browse(.saved(name)), detail: songs.count == 1 ? "1 Song" : "\(songs.count) Songs", plays: songs.isEmpty ? nil : .files(songs))
                row.icon = "music.note.list"
                return row
            case .song(let song):
                return Row(title: song.title, detail: song.artist, icon: "music.note", more: { [self] in commands(for: song) }) { [self] in playFiles(songs, at: i - firstSong) }
            }
        }
    }

    // MARK: Typing

    var pickedLetter: String { let letters = library.lists.search.letters; return letters[min(search.letter, letters.count - 1)] }

    /// Whether the bar with the letters took the button. Next is a space and Previous deletes, as on the iPod.
    func searchTakes(_ button: WheelButton) -> Bool {
        guard isTyping else { return false }
        switch button {
        case .select: write(pickedLetter)
        case .next: write(" ")
        case .previous: search.delete()
        case .playPause: playPause()
        case .menu:
            // With nothing to show, Menu leaves Search.
            guard !search.text.isEmpty else { return false }
            showResults()
        }
        return true
    }

    /// Whether the wheel reached another letter, or nil when it isn't picking letters.
    func searchTurns(_ steps: Int) -> Bool? {
        guard isTyping else { return nil }
        let wanted = max(0, min(library.lists.search.letters.count - 1, search.letter + steps))
        defer { search.letter = wanted }
        return wanted != search.letter
    }

    private func write(_ letters: String) {
        // A space in front finds nothing.
        guard !(search.text.isEmpty && letters == " ") else { return }
        search.add(letters)
        path.select(0, of: 1)
    }

    /// Closes the bar and highlights the first result.
    private func showResults() {
        search.isTyping = false
        path.select(1, of: rows.count)
    }

    /// The Mac's keyboard, in Search only. Return or Down shows the results, and any letter goes on typing.
    func type(_ event: NSEvent) -> Bool {
        guard path.screen == .browse(.search), popup == nil, !isLocked, !extras.isCovering, !backlight.isOff, event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        backlight.light()
        switch event.specialKey {
        case .delete?, .backspace?, .deleteForward?:
            guard search.isTyping else { return false }
            search.delete()
        case .carriageReturn?, .enter?, .downArrow?:
            guard search.isTyping, !search.text.isEmpty else { return false }
            showResults()
        case nil:
            // ponytail: reads finished characters only. Japanese or Chinese input needs an NSTextInputClient.
            guard let letters = event.characters, let first = letters.unicodeScalars.first, !CharacterSet.controlCharacters.contains(first),
                  search.isTyping || letters != " " else { return false }
            search.isTyping = true
            write(letters)
        default: return false
        }
        return true
    }
}

/// The dark bar in front of the results: what was typed, and the letters to pick from. Measured from a photo of a real
/// iPod classic, which docs/superpowers/specs/2026-12-23-sixth-gen-screens-design.md links to.
struct SearchBar: View {
    private static let letterWidth = 11.5
    let model: PlayerModel

    var body: some View {
        let letters = model.library.lists.search.letters, picked = min(model.search.letter, letters.count - 1)
        // The picked letter stays in the middle, except near the ends.
        let fits = model.layout.isTall ? 7 : 11, first = max(0, min(picked - fits / 2, letters.count - fits))
        HStack(spacing: 8) {
            HStack(spacing: 0.5) {
                model.label(model.search.text, 12, .regular).foregroundStyle(.black).lineLimit(1).truncationMode(.head)
                ScreenColor.quietText.frame(width: 0.75, height: 11)
            }
            .padding(.horizontal, 4)
            .frame(width: 60, height: 18, alignment: .leading)
            .background(ScreenColor.background, in: .rect(cornerRadius: 2.5))
            HStack(spacing: 0) {
                ForEach(first..<min(first + fits, letters.count), id: \.self) { i in
                    // "ß" would become two letters.
                    let capital = letters[i].uppercased()
                    Text(capital.count == 1 ? capital : letters[i]).font(.custom("Helvetica Neue", fixedSize: 12).weight(.bold)).foregroundStyle(.white)
                        .frame(width: Self.letterWidth, height: 17)
                        .background { if i == picked { RowHighlight().clipShape(.rect(cornerRadius: 2)) } }
                        .contentShape(.rect)
                        .onTapGesture { guard !model.isLocked else { return model.press(.select) }; model.search.letter = i; model.press(.select) }
                }
            }
            .padding(.horizontal, 1)
            .background(.black.opacity(0.55), in: .rect(cornerRadius: 2.5))
        }
        .padding(.horizontal, 5)
        .frame(width: model.layout.isTall ? 160 : 206, height: 32)
        .background(LinearGradient(colors: ScreenColor.panel, startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 3.5))
        .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Search text").accessibilityValue(model.search.text)
    }
}
