import SwiftUI

// Every color in the player, except for the bodies: each has its own beside it, such as in Classic.swift. Only see-through black and white stay with the drawing: those are light and shadow.

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// A body color to choose in Settings. The screen looks the same in all of them.
struct BodyColor {
    let id: String, finish: Finish
    var title: String { id.capitalized }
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
    // From here on, measured from the pictures in Apple's guide.
    static let highlightLines = [Color(hex: 0x9ADDF8), Color(hex: 0x154E83)]  // above and below
    static let titleLine = Color(hex: 0x6A6A6A)
    static let background = Color.white
    static let quietText = Color(hex: 0x4A4A4A)
    static let icon = Color(hex: 0x2B2B2B)
    static let playIcon = [Color(hex: 0x4DD7FB), Color(hex: 0x1F6FAE)]  // from the middle outward
    static let scrollTrack = Color(white: 0.9)
    static let rowLine = Color(white: 0.85)  // between albums
    static let rowIcon = [Color(hex: 0xF4F8FB), Color(hex: 0xE3ECF3), Color(hex: 0xA3BDD2)]  // behind the symbol, and the symbol
    static let bar = [Color(hex: 0xFFFFFF), Color(hex: 0xF0F0F0), Color(hex: 0xE3E3E3), Color(hex: 0xF0F0F0)]
    static let barLine = Color(hex: 0xBFBFBF)
    static let barFill = [Color(hex: 0x87ABFF), Color(hex: 0x6AA0F8), Color(hex: 0x3D89EB), Color(hex: 0x5CBBFF)]
    static let barReflection = Color(hex: 0xDCEFFC)
    static let battery = [Color(hex: 0xDDF8C8), Color(hex: 0xA1DE7D), Color(hex: 0x4F932D), Color(hex: 0x5EA43E)]
    static let batteryLow = [Color(hex: 0xF0B2A8), Color(hex: 0xE67357), Color(hex: 0xA3300B), Color(hex: 0xB3421C)]
    static let batteryEmpty = [Color(hex: 0x54585B), Color(hex: 0x65676D), Color(hex: 0x717479), Color(hex: 0xA0A4A6)]
    static let batteryEdge = Color(hex: 0x4A4B49)
    static let batterySign = Color(hex: 0x24331B)
    static let hold = Color(hex: 0xF07C1D)
    static let recording = Color(hex: 0xD9291C)
    static let lock = [Color(white: 0.62), Color(white: 0.36)]
    static let albumHeader = [Color(hex: 0x8FA3B8), Color(hex: 0x66809B)]  // above the songs of a turned cover
    static let songStripe = Color(hex: 0xF1F5F9)
    static let panel = [Color(hex: 0x4A5056), Color(hex: 0x14171A)]  // dark glass in front of the screen
    static let noCover = [Color(white: 0.96), Color(white: 0.80)]
    static let noCoverNote = Color(white: 0.62)
    static let noPhoto = Color(white: 0.88)
    static let frame = Color(white: 0.055)
    // The games.
    static let felt = [Color(hex: 0x2E8B57), Color(hex: 0x1B5E3A)]
    static let cardFront = [Color.white, Color(hex: 0xECEEF0)]
    static let cardBack = [Color(hex: 0x4C7FC4), Color(hex: 0x1F4A8A)]
    static let redSuit = Color(hex: 0xC8241B)
    static let night = [Color(hex: 0x101A33), Color(hex: 0x27375F)]
    static let bricks = [[Color(hex: 0xF2766B), Color(hex: 0xC93A2E)], [Color(hex: 0xF9B25E), Color(hex: 0xE07F17)], [Color(hex: 0xF7DF6A), Color(hex: 0xD9B31A)],
                         [Color(hex: 0x8FD67A), Color(hex: 0x4B9E37)], [Color(hex: 0x74B9F2), Color(hex: 0x2E7CC6)]]  // from the top row down
    static let pick = Color(hex: 0xFFC21A)  // around the card the wheel is on
    // The Tall's Now Playing, and the menu that drops over it.
    static let playingTop = [Color(hex: 0x585858), Color(hex: 0x020202)]
    static let playingBottom = [Color(hex: 0x5E5C5D), Color(hex: 0x2E2E2C)]
    static let playingText = Color(hex: 0xB4B4B4)
    static let playingBar = [Color(hex: 0xFCFDFF), Color(hex: 0xEDF1F0)]
    static let playingFill = [Color(hex: 0xD4E3FF), Color(hex: 0x5580CE), Color(hex: 0x6CA7EB)]
    static let playingMark = Color(hex: 0x4982DB)  // the diamond and the stars
    static let playingChoice = [Color(hex: 0x252525), Color(hex: 0x6A6869)]
    static let playingChosen = [Color(hex: 0xC2C2C2), Color(hex: 0x5A5859)]
    static let drop = [Color(hex: 0x52544F), Color(hex: 0x222222)]
    static let dropLines = [Color(hex: 0x555555), Color(hex: 0x4C4C4C)]
}

extension ScreenLayout {
    /// The Tall's blue is deeper. Its colors are measured from the pictures in its guide.
    var highlight: [Color] { self == .classic ? ScreenColor.highlight : [Color(hex: 0x4C9EDA), Color(hex: 0x4385CC), Color(hex: 0x3065C1)] }
    var highlightLines: [Color] { self == .classic ? ScreenColor.highlightLines : [Color(hex: 0x9FCBE6), Color(hex: 0x235391)] }
    var titleBar: [Color] { self == .classic ? ScreenColor.titleBar : [Color(hex: 0xFBFBFB), Color(hex: 0xB6B4B5)] }
}

/// Shiny glass: two shades above the middle, two below, and a hard line between them.
func glass(_ colors: [Color]) -> LinearGradient {
    LinearGradient(stops: zip(colors, [0, 0.5, 0.5, 1]).map { .init(color: $0, location: $1) }, startPoint: .top, endPoint: .bottom)
}
