import SwiftUI

/// A player to pick in Settings > Player. Each is drawn in a file of its own.
struct Player {
    /// What the choice is saved as.
    let id: String
    let title: String
    /// Of the window.
    let size: CGSize
    /// The first is the one it comes in.
    let colors: [BodyColor]
    /// The edge with the Hold switch.
    var hold = VerticalEdge.top
    /// Its screen is higher than it is wide. The player lies down for what needs a wide one.
    var isTall = false
    var screen = ScreenStyle()
    let view: (PlayerModel) -> AnyView

    static let all = [classic, short, tall]

    static func named(_ id: String?) -> Player { all.first { $0.id == id } ?? classic }
    func color(_ id: String?) -> BodyColor { colors.first { $0.id == id } ?? colors[0] }
}
