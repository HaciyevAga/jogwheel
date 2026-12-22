import SwiftUI

// Every color in the player. Only see-through black and white stay with the drawing: those are light and shadow.

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// The body colors to choose from in Settings. The screen looks the same in all of them.
enum BodyColor: String, CaseIterable {
    case silver, black, gray

    var title: String { rawValue.capitalized }

    var finish: Finish {
        switch self {
        case .silver:
            Finish(body: [Color(hex: 0xE0E7E6), Color(hex: 0xCBCFD2), Color(hex: 0xB6BABD), Color(hex: 0x909698)], wheel: [Color(hex: 0xF9FAFC)],
                   labels: Color(hex: 0xA3A6AB), button: [Color(hex: 0xBFC2C6), Color(hex: 0xE1E4E6)], edge: Finish.bevel, shine: 1)
        case .black:  // 2007. The wheel is slightly lighter than the body, and a thin line keeps the edge visible on a dark desktop.
            Finish(body: [Color(hex: 0x28292B), Color(hex: 0x2B2C31), Color(hex: 0x27272F), Color(hex: 0x1D1E20)], wheel: [Color(hex: 0x3B3F42), Color(hex: 0x34373E)],
                   labels: Color(hex: 0xEEF1F6), button: [Color(hex: 0x25262C), Color(hex: 0x393B42)], edge: [Color(hex: 0x56575C)], shine: 0.2)
        case .gray:  // 2008 and later. The wheel is darker than the body.
            Finish(body: [Color(hex: 0x89878A), Color(hex: 0x646265), Color(hex: 0x3E3E40), Color(hex: 0x272727)], wheel: [Color(hex: 0x2C2C2C)],
                   labels: Color(hex: 0xE5E5E5), button: [Color(hex: 0x3D3D3D), Color(hex: 0x69676A)], edge: Finish.bevel, shine: 0.4)
        }
    }
}

/// How one body color is painted. Lists run from top to bottom.
struct Finish {
    static let bevel = [Color.white.opacity(0.45), .black.opacity(0.35)]

    /// Top, middle, lower, bottom edge.
    let body: [Color]
    let wheel: [Color]
    let labels: Color
    let button: [Color]
    let edge: [Color]
    /// How brightly the grain and the cut edges catch the light. At full strength they would turn dark metal gray.
    let shine: Double
}

enum ScreenColor {
    static let highlight = [Color(hex: 0x3DB6E5), Color(hex: 0x0E9DD5), Color(hex: 0x0388CD)]
    static let titleBar = [Color(hex: 0xFAFBFD), Color(hex: 0xA4ACAE)]
    static let titleLine = Color(white: 0.6)
    static let background = [Color.white, Color(white: 0.94)]
    static let scrollTrack = Color(white: 0.9)
    static let bar = [Color(white: 0.80), Color(white: 0.95)]
    static let barLine = Color(white: 0.55)
    static let noCover = [Color(white: 0.96), Color(white: 0.80)]
    static let noCoverNote = Color(white: 0.62)
    static let frame = Color(white: 0.055)
}
