import AVFoundation
import Observation
import SwiftUI

nonisolated extension AudioTags {
    /// The words of the song, from the file's own tags. Nil without any.
    @concurrent static func lyrics(path: String) async -> String? {
        let url = URL(filePath: path)
        // macOS doesn't pass on the lyrics in FLAC files.
        let text = url.pathExtension.lowercased() == "flac" ? flacLyrics(url) : try? await AVURLAsset(url: url).load(.lyrics)
        return text.flatMap(tidyLyrics)
    }

    static func tidyLyrics(_ text: String) -> String? {
        // Some programs put the time in front of every line: [01:23.45]
        let plain = text.prefix(100_000).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacing(/(?m)^(\[\d{1,3}:\d\d([.:]\d{1,3})?\])+ ?/, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return plain.isEmpty ? nil : plain
    }

    /// FLAC starts with blocks: one byte for the kind, three for the length. Kind 4 is a list of texts like "LYRICS=...".
    private static func flacLyrics(_ url: URL) -> String? {
        guard let file = try? FileHandle(forReadingFrom: url), (try? file.read(upToCount: 4)) == Data("fLaC".utf8) else { return nil }
        while let head = try? file.read(upToCount: 4), head.count == 4 {
            let size = head[1...3].reduce(0) { $0 << 8 | Int($1) }
            if head[0] & 0x7F == 4 { return (try? file.read(upToCount: size)).flatMap(flacLyrics) }
            guard head[0] & 0x80 == 0, let here = try? file.offset(), (try? file.seek(toOffset: here + UInt64(size))) != nil else { return nil }
        }
        return nil
    }
    static func flacLyrics(_ block: Data) -> String? {
        var rest = block[...]
        /// Texts and counts start with a length of four bytes, lowest first. A broken file may claim any length.
        func number() -> Int? {
            guard rest.count >= 4 else { return nil }
            defer { rest = rest.dropFirst(4) }
            return rest.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        func text() -> Data? {
            guard let size = number(), size <= rest.count else { return nil }
            defer { rest = rest.dropFirst(size) }
            return rest.prefix(size)
        }
        guard text() != nil, let count = number() else { return nil }  // the program that wrote the file
        for _ in 0..<count {
            guard let entry = text() else { return nil }
            let parts = String(decoding: entry, as: UTF8.self).split(separator: "=", maxSplits: 1)
            if parts.count == 2, ["LYRICS", "UNSYNCEDLYRICS"].contains(parts[0].uppercased()) { return String(parts[1]) }
        }
        return nil
    }
}

/// The current song's lyrics, and how far they are scrolled.
@Observable final class Lyrics {
    private(set) var text: String?
    private(set) var top = 0.0
    /// Of the whole text, once it is on the screen.
    var height = 0.0
    /// Roughly.
    var oneLine = 14.0
    /// Exactly one line. The typefaces differ, and an error would add up over a long song.
    var line: Double { height / max(1, (height / oneLine).rounded()) }
    /// The height there is for them.
    var room = 146.0
    /// What fits of whole lines, so that none is cut.
    var visible: Double { max(line, 1) * (room / max(line, 1)).rounded(.down) }
    @ObservationIgnored private var path: String?

    /// `onNone` is called when this song has no lyrics.
    func load(_ path: String?, onNone: @escaping () -> Void) {
        guard path != self.path else { return }
        self.path = path
        Task {
            let found = if let path { await AudioTags.lyrics(path: path) } else { String?.none }
            guard path == self.path else { return }
            show(found)
            if found == nil { onNone() }
        }
    }
    func show(_ text: String?) { (self.text, top) = (text, 0) }

    /// Moves by lines. Says whether anything moved.
    func scroll(_ lines: Int) -> Bool {
        let before = top
        top = max(0, min(top + Double(lines) * line, height - visible))
        return top != before
    }
}

/// Fills Now Playing. The song goes on, and the wheel scrolls.
struct LyricsView: View {
    let model: PlayerModel

    var body: some View {
        let lyrics = model.lyrics, isLong = lyrics.height > lyrics.visible + 1
        let text = lyrics.text ?? ""
        model.label(text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 7).padding(.trailing, 13)
            .onGeometryChange(for: Double.self) { $0.size.height } action: { lyrics.height = $0 }
            .offset(y: -lyrics.top)
            .frame(height: lyrics.visible, alignment: .top)
            .clipShape(Rectangle().offset(y: 1))  // in Chicago, the tail of a "y" reaches into the next line
            .background { Text("A").font(model.typeface.font(12, for: text)).hidden().onGeometryChange(for: Double.self) { $0.size.height } action: { lyrics.oneLine = $0 } }
            .frame(maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if isLong {
                    GeometryReader { g in
                        let bar = max(14, g.size.height * lyrics.visible / lyrics.height)
                        Capsule().fill(LinearGradient(colors: model.layout.highlight, startPoint: .top, endPoint: .bottom)).frame(width: 6, height: bar)
                            .offset(x: 1, y: (g.size.height - bar) * lyrics.top / (lyrics.height - lyrics.visible))
                    }
                    .frame(width: 8).background(ScreenColor.scrollTrack)
                }
            }
    }
}
