import SwiftUI

/// What a player's screen measures and how much fits on it. One pixel of the originals is 0.7 points: the classic has 320 x 240 of them, the Tall 240 x 376.
nonisolated enum ScreenLayout: Hashable, Sendable {
    case classic
    /// The Tall, with or without the preview panel below its main menu.
    case tall(panel: Bool)
    /// The Tall on its side. That is almost the classic's screen, so it shows the classic's layouts.
    case side

    static let panel = 55.0

    var size: CGSize {
        switch self {
        case .classic: CGSize(width: 226, height: 170)
        case .tall: CGSize(width: 168, height: 263)
        case .side: CGSize(width: 263, height: 168)
        }
    }
    var isTall: Bool { if case .tall = self { true } else { false } }
    /// Below the title.
    var height: Double { size.height - TitleBar.height }

    /// Rows on one screen, or thumbnails.
    func fits(_ screen: Screen) -> Int {
        guard case .tall(let panel) = self else { return screen.fits }
        return switch screen {
        case .main where panel: 9
        case .media(.album): columns(screen) * 6
        case .extra(.quiz): screen.fits  // the question takes the rest
        default: screen.fits == 8 ? 11 : screen.fits == 4 ? 6 : screen.fits
        }
    }
    /// More than one only for thumbnails.
    func columns(_ screen: Screen) -> Int { isTall && screen.columns > 1 ? 4 : screen.columns }

    func rowHeight(on screen: Screen) -> Double {
        guard case .tall(let panel) = self else { return 19 }
        return screen == .main && panel ? (height - Self.panel) / 9 : height / 11
    }
    /// Of the rows with a cover. On the classic 55 of the original's pixels, so that four fill the screen.
    var coverHeight: Double { isTall ? height / 6 : 38.5 }
}

extension EnvironmentValues { @Entry var layout = ScreenLayout.classic }
