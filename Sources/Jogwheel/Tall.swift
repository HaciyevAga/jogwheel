import SwiftUI

// An iPod nano (5th generation), drawn from scratch. The real body is 90.7 x 38.7 mm. Its proportions are measured from the drawing in Apple's guide (page 4):
// https://cdsassets.apple.com/live/6GJYWVAV/user/ma1194_ipod_nano_5th_gen_userguide.pdf
// Colors, and how the light falls on the round front, are measured from photos of all nine:
// https://everymac.com/systems/apple/ipod/specs/ipod-5th-generation-5g-nano-specs.html, and for silver, black and purple also
// https://commons.wikimedia.org/wiki/File:IPod_nano_5G.png

extension Player {
    static let tall = Player(id: "tall", title: "Tall", size: CGSize(width: TallBody.front.width, height: TallBody.front.height + HoldSwitch.lip), colors: [
        BodyColor(id: "silver", finish:
            Finish(body: [Color(hex: 0xF3F4F5), Color(hex: 0xC4C6C8), Color(hex: 0x95999C), Color(hex: 0x6D7174)], wheel: darkWheel, labels: Color(hex: 0xF2F3F5),
                   button: [Color(hex: 0xB1B5B8), Color(hex: 0xDCDEE0)], edge: Finish.bevel, shine: 0.6)),
        BodyColor(id: "black", finish:
            Finish(body: [Color(hex: 0x5D5D5F), Color(hex: 0x343436), Color(hex: 0x29292B), Color(hex: 0x1D1D1F)], wheel: darkWheel, labels: Color(hex: 0xF2F3F5),
                   button: [Color(hex: 0x29292B), Color(hex: 0x3E3E41)], edge: [Color(hex: 0x56575C)], shine: 0.2)),
        polished("purple", 0xB2A3C9, 0x7769A6, 0x584686, 0x2C1F55),
        polished("blue", 0x59C3F3, 0x00A5DC, 0x0070B2, 0x0A4972),
        polished("green", 0x54BF7B, 0x03A65A, 0x03723D, 0x004623),
        polished("orange", 0xFFC768, 0xF8991E, 0xDD6B2F, 0xAA4225),
        polished("yellow", 0xFFF11C, 0xFFDE01, 0xDDAF25, 0xBD8528),
        polished("pink", 0xF18CB6, 0xE00A8A, 0xC21A6B, 0x771641),
        polished("red", 0xE83D6A, 0xDC1D30, 0xB01F22, 0x7D1410),
    ], isTall: true, screen: screen) { AnyView(TallBody(model: $0)) }

    /// A deeper blue, measured from the pictures in the guide.
    private static let screen = ScreenStyle(highlight: [Color(hex: 0x4C9EDA), Color(hex: 0x4385CC), Color(hex: 0x3065C1)], highlightLines: [Color(hex: 0x9FCBE6), Color(hex: 0x235391)],
                                            titleBar: [Color(hex: 0xFBFBFB), Color(hex: 0xB6B4B5)])

    private static let darkWheel = [Color(hex: 0x1F2022), Color(hex: 0x17181A)]

    /// The colored ones have a white wheel, and a centre button like the body.
    private static func polished(_ id: String, _ light: UInt32, _ middle: UInt32, _ shade: UInt32, _ edge: UInt32) -> BodyColor {
        BodyColor(id: id, finish: Finish(body: [light, middle, shade, edge].map(Color.init(hex:)), wheel: [Color(hex: 0xF9FAFC)], labels: Color(hex: 0x868A90),
                                         button: [Color(hex: shade), Color(hex: middle)], edge: Finish.bevel, shine: 0.4))
    }
}

/// Upright, or on its side with the wheel on the right. Both are laid out as they are seen rather than rotated,
/// so that covers, videos and the wheel work the same way. DevicePanel turns from one to the other.
struct TallBody: View {
    static let front = CGSize(width: 217, height: 510)
    private static let glass = CGPoint(x: 16.5, y: 17), wheel = CGPoint(x: 33.5, y: 321), hold = (start: 22.0, width: 17.0)
    let model: PlayerModel

    var body: some View {
        let lies = model.layout == .side, front = lies ? CGSize(width: Self.front.height, height: Self.front.width) : Self.front
        let glass = lies ? CGPoint(x: Self.glass.y, y: Self.glass.x) : Self.glass, wheel = lies ? CGPoint(x: Self.wheel.y, y: Self.wheel.x) : Self.wheel
        // The switch is on the top edge, near the left. That corner is the lower left one when the player lies.
        let hold = lies ? Self.front.width - Self.hold.start - Self.hold.width : Self.hold.start, target = 12.0
        ZStack(alignment: .topLeading) {
            Display(model: model, border: CGSize(width: 8, height: 8)).id(model.layout).offset(x: glass.x, y: glass.y)
            WheelView(model: model, size: 150, hub: 0.484, lettering: 150.0 / 168, inset: 12.5, lies: lies).offset(x: wheel.x, y: wheel.y)
        }
        .frame(width: front.width, height: front.height, alignment: .topLeading)
        .background { metal(lies: lies).gesture(WindowDragGesture()) }
        .padding(lies ? .leading : .top, HoldSwitch.lip)
        .background(alignment: .topLeading) {
            HoldSwitch(isOn: model.isLocked, finish: model.color.finish, width: Self.hold.width)
                .turned(lies, from: CGSize(width: Self.hold.width, height: HoldSwitch.lip + 1))
                .padding(lies ? .top : .leading, hold)
        }
        // Easier to hit than the four points you see.
        .overlay(alignment: .topLeading) {
            Color.clear.frame(width: lies ? target : Self.hold.width + target, height: lies ? Self.hold.width + target : target).contentShape(.rect)
                .padding(lies ? .top : .leading, hold - target / 2)
                .onTapGesture { model.isLocked.toggle() }
                .help(model.isLocked ? "Hold is on" : "Hold: switches the wheel and buttons off")
                .accessibilityRepresentation { Toggle("Hold", isOn: Bindable(model).isLocked) }
        }
    }

    /// Polished and curved from side to side: dark at both edges, with a streak of light that ends sharply.
    private func metal(lies: Bool) -> some View {
        let finish = model.color.finish, shell = RoundedRectangle(cornerRadius: 5, style: .continuous), (light, middle, shade, edge) = (finish.body[0], finish.body[1], finish.body[2], finish.body[3])
        return ZStack {
            LinearGradient(stops: [(edge, 0), (middle, 0.045), (shade, 0.2), (middle, 0.45), (light, 0.75), (middle, 0.78), (shade, 0.9), (edge, 1)].map { .init(color: $0, location: $1) },
                           startPoint: .leading, endPoint: .trailing)
            grain.opacity(finish.shine * 0.3)
        }
        .turned(lies, from: Self.front)
        .clipShape(shell)
        .overlay { shell.strokeBorder(vertical(finish.edge), lineWidth: 0.75) }
        .contentShape(shell)
    }
}

private extension View {
    /// A drawing of this size, turned a quarter to the left with the player.
    @ViewBuilder func turned(_ lies: Bool, from size: CGSize) -> some View {
        if lies { frame(width: size.width, height: size.height).rotationEffect(.degrees(-90)).frame(width: size.height, height: size.width) } else { self }
    }
}
