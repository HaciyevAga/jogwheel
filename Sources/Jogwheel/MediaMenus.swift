import SwiftUI

/// The screens for videos, photos and notes, and the settings of the screen itself. Each is a `Screen` too, as `.media(…)`.
nonisolated enum Media: Hashable, Sendable {
    case brightness, backlight

    var title: String {
        switch self {
        case .brightness: "Brightness"
        case .backlight: "Backlight"
        }
    }
}

extension PlayerModel {
    func rows(for screen: Media) -> [Row] {
        switch screen {
        case .brightness: []
        case .backlight: Backlight.times.map { time in Row(title: Backlight.title(time), detail: time == backlight.time ? "✓" : "") { [self] in backlight.time = time } }
        }
    }

    /// Whether the wheel changed something, or nil if this isn't a screen where it does more than move through a list.
    func mediaTurns(_ steps: Int) -> Bool? {
        switch path.screen {
        case .media(.brightness): backlight.turn(steps)
        default: nil
        }
    }
}

struct MediaView: View {
    let model: PlayerModel, screen: Media

    var body: some View {
        switch screen {
        case .brightness: BrightnessView(model: model)
        case .backlight: MenuView(model: model)
        }
    }
}
