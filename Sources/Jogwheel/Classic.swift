import SwiftUI

// An iPod classic (6th generation), drawn from scratch. The real body is 103.5 x 61.8 mm with a
// 2.5-inch 4:3 screen, a wheel 61% of the body's width, and equal margins beside and above the screen.
// Its grain was measured from photos: https://commons.wikimedia.org/wiki/File:IPod_Classic_6th_Generation_120_GB_-_front.jpg

extension Player {
    static let classic = Player(id: "classic", title: "Classic", size: CGSize(width: 275, height: 460 + HoldSwitch.lip), colors: [
        BodyColor(id: "silver", finish:
            Finish(body: [Color(hex: 0xE0E7E6), Color(hex: 0xCBCFD2), Color(hex: 0xB6BABD), Color(hex: 0x909698)], wheel: [Color(hex: 0xF9FAFC)],
                   labels: Color(hex: 0xA3A6AB), button: [Color(hex: 0xBFC2C6), Color(hex: 0xE1E4E6)], edge: Finish.bevel, shine: 1)),
        // 2007. The wheel is slightly lighter than the body, and a thin line keeps the edge visible on a dark desktop.
        BodyColor(id: "black", finish:
            Finish(body: [Color(hex: 0x28292B), Color(hex: 0x2B2C31), Color(hex: 0x27272F), Color(hex: 0x1D1E20)], wheel: [Color(hex: 0x3B3F42), Color(hex: 0x34373E)],
                   labels: Color(hex: 0xEEF1F6), button: [Color(hex: 0x25262C), Color(hex: 0x393B42)], edge: [Color(hex: 0x56575C)], shine: 0.2)),
        // 2008 and later. The wheel is darker than the body.
        BodyColor(id: "gray", finish:
            Finish(body: [Color(hex: 0x89878A), Color(hex: 0x646265), Color(hex: 0x3E3E40), Color(hex: 0x272727)], wheel: [Color(hex: 0x2C2C2C)],
                   labels: Color(hex: 0xE5E5E5), button: [Color(hex: 0x3D3D3D), Color(hex: 0x69676A)], edge: Finish.bevel, shine: 0.4)),
    ]) { AnyView(ClassicBody(model: $0)) }
}

private struct ClassicBody: View {
    let model: PlayerModel

    var body: some View {
        ZStack(alignment: .top) {
            Display(model: model).padding(.top, 20)
            WheelView(model: model, size: 168).padding(.top, 241)
        }
        .frame(width: Player.classic.size.width, height: Player.classic.size.height - HoldSwitch.lip, alignment: .top)
        .background { metal.gesture(WindowDragGesture()) }
        .padding(.top, HoldSwitch.lip)
        .background(alignment: .topLeading) { HoldSwitch(isOn: model.isLocked, finish: model.color.finish).padding(.leading, 37) }
        // Easier to hit than the four points you see.
        .overlay(alignment: .topLeading) {
            Color.clear.frame(width: 60, height: 12).contentShape(.rect).padding(.leading, 37)
                .onTapGesture { model.isLocked.toggle() }
                .help(model.isLocked ? "Hold is on" : "Hold: switches the wheel and buttons off")
                .accessibilityRepresentation { Toggle("Hold", isOn: Bindable(model).isLocked) }
        }
    }

    /// Light comes from above, and the bottom edge curves away from it.
    private var metal: some View {
        let shell = RoundedRectangle(cornerRadius: 24, style: .continuous), finish = model.color.finish
        return ZStack {
            LinearGradient(stops: zip(finish.body, [0, 0.5, 0.9, 1]).map { .init(color: $0, location: $1) }, startPoint: .top, endPoint: .bottom)
            grain.opacity(finish.shine)
        }
        .clipShape(shell)
        .overlay { shell.strokeBorder(vertical(finish.edge), lineWidth: 0.75) }
        .contentShape(shell)
    }
}
