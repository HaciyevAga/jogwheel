import CoreText
import Observation
import SwiftUI

nonisolated enum NoteText {
    /// Longer than most novels. The original stops after 4 KB.
    static let limit = 4_000_000

    static func makeHelvetica() -> CTFont { CTFontCreateWithName("Helvetica Neue" as CFString, 12, nil) }

    /// Nil if the file can't be read.
    static func read(_ file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard var data = try? handle.read(upToCount: limit) ?? Data() else { return nil }
        if data.count == limit, let end = data.lastIndex(of: 0x0A) { data = Data(data[..<end]) }
        if let text = String(data: data, encoding: .utf8) { return text }
        // Older files and those from Windows don't say how they are written. macOS makes a good guess.
        var text: NSString?
        NSString.stringEncoding(for: data, encodingOptions: nil, convertedString: &text, usedLossyConversion: nil)
        return text as String? ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self)
    }

    /// The text in lines that fit. Drawing a few lines at a time stays fast however long the text is.
    static func lines(of text: String, font: CTFont, width: Double) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).flatMap { paragraph -> [String] in
            guard !paragraph.isEmpty else { return [""] }
            let whole = paragraph.replacing("\t", with: "    ") as NSString
            let setter = CTTypesetterCreateWithAttributedString(NSAttributedString(string: whole as String, attributes: [.font: font]))
            var lines: [String] = [], start = 0
            while start < whole.length {
                let length = max(1, CTTypesetterSuggestLineBreak(setter, start, width))
                var line = Substring(whole.substring(with: NSRange(location: start, length: length)))
                while line.last?.isWhitespace == true { line.removeLast() }
                lines.append(String(line))
                start += length
            }
            return lines
        }
    }
}

/// The note on the screen.
@Observable final class NoteReader {
    private(set) var lines: [String] = []
    private(set) var font = NoteText.makeHelvetica()
    private(set) var problem: String?
    @ObservationIgnored private var loading: Task<Void, Never>?

    func open(_ file: FoundFile, in typeface: Typeface, on layout: ScreenLayout = .classic) {
        loading?.cancel()
        (lines, problem) = ([], nil)
        let wantsChicago = typeface == .chicago
        loading = Task {
            // Swift doesn't let a font cross into the background, so each side makes its own.
            let page = await Task.detached(priority: .userInitiated) { () -> (lines: [String], isChicago: Bool)? in
                guard let text = NoteText.read(file.url) else { return nil }
                // One typeface for the whole note.
                let letters = String(text.filter { !$0.isNewline && $0 != "\t" })
                let chicago = wantsChicago ? Typeface.makeChicago().flatMap { Typeface.has($0, letters) ? $0 : nil } : nil
                return (NoteText.lines(of: text, font: chicago ?? NoteText.makeHelvetica(), width: layout.size.width - 18), chicago != nil)
            }.value
            if Task.isCancelled { return }
            guard let page else { return problem = "This note can't be read." }
            font = (page.isChicago ? Typeface.chicagoFont : nil) ?? NoteText.makeHelvetica()
            lines = page.lines
            if page.lines == [""] { problem = "This note is empty." }
        }
    }
}

struct NoteView: View {
    nonisolated static let lineHeight = 15.0
    nonisolated static func fits(_ layout: ScreenLayout) -> Int { Int(layout.height / lineHeight) }
    let model: PlayerModel

    var body: some View {
        let note = model.media.note, first = model.path.selected, fits = Self.fits(model.layout)
        VStack(alignment: .leading, spacing: 0) {
            if let problem = note.problem { model.label(problem, 11).foregroundStyle(ScreenColor.quietText) }
            ForEach(first..<max(first, min(first + fits, note.lines.count)), id: \.self) { i in
                Text(note.lines[i]).font(Font(note.font)).fixedSize().frame(height: Self.lineHeight)
            }
        }
        .padding(.horizontal, 5).padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .trailing) { if note.lines.count > fits { ScrollStrip(first: first, fits: fits, count: note.lines.count) } }
        .accessibilityElement(children: .combine)
    }
}
