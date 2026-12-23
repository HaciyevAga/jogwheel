import AppKit
import CoreText
import SwiftUI

/// The lettering on the screen. The first iPods used Chicago; the iPod classic used Helvetica.
enum Typeface: String {
    case chicago, helvetica
    var title: String { rawValue.capitalized }
    var other: Typeface { self == .chicago ? .helvetica : .chicago }

    /// `size` and `weight` are Helvetica's. Chicago is always 12, the size it was drawn for: there its strokes are exactly one point wide.
    func font(_ size: CGFloat, _ weight: Font.Weight = .bold, for text: String) -> Font {
        if self == .chicago, let chicago = Self.chicagoFont, Self.has(chicago, text) { return Font(chicago) }
        return .custom("Helvetica Neue", fixedSize: size).weight(weight)
    }

    /// ChicagoFLF by Robin Casady, who put it in the public domain: https://fontlibrary.org/font/chicagoflf
    static let chicagoFont = makeChicago()
    nonisolated static func makeChicago() -> CTFont? {
        var file = Bundle.main.url(forResource: "ChicagoFLF", withExtension: "ttf")
        #if DEBUG
        // Tests run without an app around them.
        file = file ?? URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/ChicagoFLF.ttf").standardized
        #endif
        guard let file, let found = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor], let first = found.first else { return nil }
        return CTFontCreateWithFontDescriptor(first, 12, nil)
    }

    /// Chicago knows only Western European letters. Titles it can't write whole are set in Helvetica, rather than mixing both in one word.
    nonisolated static func has(_ font: CTFont, _ text: String) -> Bool {
        let letters = Array(text.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: letters.count)
        return letters.isEmpty || CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count)
    }
}
