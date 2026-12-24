import SwiftUI

// An iPod nano (3rd generation), drawn from scratch. The real body is 69.8 x 52.3 mm with a 2-inch 4:3 screen, so with a screen as large as the classic's it is
// 291 x 388 points. The rest is from the drawing in Apple's guide (page 5) and from a photo of the front, which agree to within a point or two:
// https://web.archive.org/web/20121119013313id_/http://manuals.info.apple.com/en_US/iPod_nano_3rd_gen_Features_Guide.pdf
// https://commons.wikimedia.org/wiki/File:IPod_nano_3g_black.jpg

// The colors are from photos of real ones, corrected so that the white wheel is white:
// silver https://commons.wikimedia.org/wiki/File:IPod_Nano_3rd_Gen.jpg and https://www.flickr.com/photos/71904160@N00/2288778545
// black  the photo above and https://commons.wikimedia.org/wiki/File:3G_Ipod_nano_package.jpg
// blue   https://www.flickr.com/photos/49503056657@N01/8598986522
// green  https://www.flickr.com/photos/12568296@N06/1690036226 (its orange light hides the red part, which is from Apple's own picture)
// pink   https://live.staticflickr.com/2033/2288772376_51d956ffba_b.jpg
// red    https://www.flickr.com/photos/36565036@N00/1395633009 and https://www.flickr.com/photos/69009517@N00/1355967725

extension Player {
    static let short = Player(id: "short", title: "Short", size: CGSize(width: 291, height: 388 + HoldSwitch.lip), colors: [
        white("silver", [0xD9DDDF, 0xCACDCF, 0xBDC0C2, 0x9A9D9E], button: [0xBBBEC0, 0xD6D9DB], shine: 0.9),
        // The only one with a dark wheel, darker than the body.
        BodyColor(id: "black", finish:
            Finish(body: [0x505156, 0x4A4B4F, 0x454649, 0x37373A].map { Color(hex: $0) }, wheel: [Color(hex: 0x1F2024), Color(hex: 0x17181B)],
                   labels: Color(hex: 0xEEF1F6), button: [Color(hex: 0x3F4044), Color(hex: 0x4F5054)], edge: Finish.bevel, shine: 0.3)),
        white("blue", [0x91D4D7, 0x86C5C8, 0x7DB8BB, 0x659699], button: [0x7CB6B9, 0x8ED1D4], shine: 0.7),
        white("green", [0xA6E6B6, 0x9AD6A9, 0x90C89E, 0x75A481], button: [0x8EC69C, 0xA3E3B3], shine: 0.7),
        white("pink", [0xE956A1, 0xD94F95, 0xCB498B, 0xA63A71], button: [0xC9488A, 0xE6549E], shine: 0.5),
        white("red", [0xBB1F48, 0xAE1C42, 0xA3193D, 0x851330], button: [0xA1193C, 0xB91E46], shine: 0.35),
    ], hold: .bottom, screen: screen) { AnyView(ShortBody(model: $0)) }

    /// From the pictures of the screen in the guide (pages 9 and 26). Everything else in them is as on the classic.
    private static let screen = ScreenStyle(
        highlight: [Color(hex: 0x3A9DD8), Color(hex: 0x3283D5), Color(hex: 0x236BC4)], highlightLines: [Color(hex: 0x91C7E9), Color(hex: 0x244E7E)],
        playIcon: [Color(hex: 0x4CBBF1), Color(hex: 0x1F5C96)], barFill: [Color(hex: 0x7D99FC), Color(hex: 0x6185F5), Color(hex: 0x3275EA), Color(hex: 0x62ADF7)],
        barReflection: Color(hex: 0xD1E6F7), battery: CGSize(width: 13, height: 6.5), centersNowPlaying: true)

    /// With a white wheel around a button of the body's own metal.
    private static func white(_ id: String, _ body: [UInt32], button: [UInt32], shine: Double) -> BodyColor {
        BodyColor(id: id, finish: Finish(body: body.map { Color(hex: $0) }, wheel: [Color(hex: 0xF9FAFC)], labels: Color(hex: 0x9A9DA2), button: button.map { Color(hex: $0) }, edge: Finish.bevel, shine: shine))
    }
}

private struct ShortBody: View {
    let model: PlayerModel

    var body: some View {
        ZStack(alignment: .top) {
            Display(model: model, border: CGSize(width: 11, height: 5)).padding(.top, 21)
            WheelView(model: model, size: 150, hub: 0.485, lettering: 1.15).padding(.top, 216)
        }
        .frame(width: Player.short.size.width, height: Player.short.size.height - HoldSwitch.lip, alignment: .top)
        .background { Metal(finish: model.color.finish, corner: 30, sides: 14).gesture(WindowDragGesture()) }
        .holdSwitch(model, leading: 39, width: 20)
    }
}
