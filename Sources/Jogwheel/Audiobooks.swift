import AVFoundation
import Observation

// Audiobooks are .m4b files. They have chapters, go on where you stopped, can play faster or slower, and stay out of
// Songs, Albums and shuffle.

extension Track {
    nonisolated var isBook: Bool { path.lowercased().hasSuffix(".m4b") }
}

nonisolated struct Chapter: Hashable, Sendable { var title: String, start: Double }

nonisolated enum BookSpeed: String, CaseIterable, Sendable {
    case slower, normal, faster
    var title: String { rawValue.capitalized }
    var rate: Double {
        switch self {
        case .slower: 0.75
        case .normal: 1
        case .faster: 1.25
        }
    }
}

nonisolated extension AudioTags {
    /// Empty for a book without chapters.
    @concurrent static func chapters(path: String) async -> [Chapter] {
        let asset = AVURLAsset(url: URL(filePath: path))
        guard let languages = try? await asset.load(.availableChapterLocales), !languages.isEmpty else { return [] }
        // Most files don't say which language their chapters are in, and then asking for the user's finds nothing.
        let wanted = Bundle.preferredLocalizations(from: languages.map(\.identifier)).first
        let language = languages.first { $0.identifier == wanted } ?? languages[0]
        var chapters: [Chapter] = []
        for group in (try? await asset.loadChapterMetadataGroups(withTitleLocale: language, containingItemsWithCommonKeys: [])) ?? [] {
            let title = try? await AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle).first?.load(.stringValue)
            let name = title?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300) ?? "", start = group.timeRange.start.seconds
            if start.isFinite { chapters.append(Chapter(title: name.isEmpty ? "Chapter \(chapters.count + 1)" : String(name), start: max(0, start))) }
        }
        return chapters.sorted { $0.start < $1.start }
    }
}

/// The chapters of the books that were opened or played. A book that hasn't been read yet has none here.
@Observable final class BookChapters {
    private(set) var of: [Track: [Chapter]] = [:]

    func load(_ book: Track) async {
        if of[book] == nil { of[book] = await AudioTags.chapters(path: book.path) }
    }
}

extension LocalPlayer {
    /// Chapters of the book that is playing, and which one that is.
    var chapters: [Chapter] { song.flatMap { chapterList.of[$0] } ?? [] }
    var chapter: Int? { chapters.lastIndex { $0.start <= sound.currentTime + 0.1 } }

    /// Remembers where the current book is. The first second doesn't count, so a finished book starts over.
    func savePlace() {
        guard let song, song.isBook else { return }
        let now = sound.currentTime
        bookPlaces[song.key] = now > 1 ? now : nil
    }

    /// Moves to the next chapter, or to the start of this one, and from there to the one before. False if there is none.
    func skipChapter(_ step: Int) -> Bool {
        guard let chapter else { return false }
        if step > 0 {
            guard chapter + 1 < chapters.count else { return false }
            seek(to: chapters[chapter + 1].start)
        } else {
            seek(to: chapters[sound.currentTime - chapters[chapter].start > 3 ? chapter : max(0, chapter - 1)].start)
        }
        return true
    }
}

// MARK: Music > Audiobooks, and Settings > Audiobooks

extension PlayerModel {
    /// Play on a book goes on where it stopped.
    var bookRows: [Row] {
        library.books.map { book in
            Row(title: book.title, opens: true, plays: .files([book])) { [self] in
                open(.audiobook(book))
                Task { await files.chapterList.load(book) }
            }
        }
    }

    /// Resume, then the chapters with their lengths.
    func chapterRows(of book: Track) -> [Row] {
        guard let chapters = files.chapterList.of[book] else { return [] }
        let resume = files.bookPlaces[book.key].map { place in [Row(title: "Resume", detail: clock(place)) { [self] in playFiles([book]) }] } ?? []
        if chapters.isEmpty { return resume + [Row(title: "Play from the Start") { [self] in playFiles([book], from: 0) }] }
        let ends = chapters.dropFirst().map(\.start) + [max(book.duration, chapters.last!.start)]
        return resume + zip(chapters, ends).map { chapter, end in
            Row(title: chapter.title, detail: clock(end - chapter.start)) { [self] in playFiles([book], from: chapter.start) }
        }
    }

    var bookSpeedRow: Row {
        Row(title: "Audiobooks", detail: files.bookSpeed.title, opens: true) { [self] in
            open(.bookSpeed)
            move(to: BookSpeed.allCases.firstIndex(of: files.bookSpeed)!)
        }
    }
    var bookSpeedRows: [Row] {
        BookSpeed.allCases.map { s in Row(title: s.title, detail: s == files.bookSpeed ? "✓" : "") { [self] in files.bookSpeed = s } }
    }
}
