import SwiftUI

// What the players share: the screen, the wheel and the metal's grain. Each player's body is in a file of its own, such as Classic.swift.

// The screen is copied from the 320 x 240 pictures in Apple's guide, where one of its pixels is 0.7 points here:
// https://cdsassets.apple.com/live/6GJYWVAV/user/ma1195_ipod_classic_160gb_user_guide.pdf (pages 8, 13 and 24)
// The guide has no picture of the album lists. Those are measured from a photo: https://the-gadgeteer.com/assets/apple-ipod-classic-26.jpg

extension PlayerModel {
    /// Text on the screen, in the typeface the user picked. `size` and `weight` count for Helvetica only.
    func label(_ text: String, _ size: CGFloat = 12, _ weight: Font.Weight = .bold) -> Text { Text(text).font(typeface.font(size, weight, for: text)) }
}

func vertical(_ colors: [Color]) -> LinearGradient { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) }
func vertical(_ top: Color, _ bottom: Color) -> LinearGradient { vertical([top, bottom]) }

/// Blasted aluminium's fine sparkle: light and dark specks, made once and tiled.
let grain: Image = {
    let side = 512
    var seed: UInt32 = 1
    func random() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8) / Double(1 << 24) }
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    for i in 0..<side * side {
        let speck = (random() + random() + random() - 1.5) / 1.5  // mostly faint, sometimes bright
        let strength = UInt8(abs(speck) * (speck > 0 ? 115 : 45))  // on light metal, white needs more to show
        pixels[i * 4 + 3] = strength
        if speck > 0 { for c in 0..<3 { pixels[i * 4 + c] = strength } }
    }
    let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!,
                        decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    return Image(decorative: image, scale: 2).resizable(resizingMode: .tile)
}()

/// A soft diagonal band of reflected light. It slides as the player is moved across the desktop, like light on real glass.
/// Core Animation draws it, because redrawing the player for every step of a drag took a whole processor core.
private struct Gleam: NSViewRepresentable {
    let strength: Double, spread: Double

    func makeNSView(context: Context) -> Band { Band(strength: strength, spread: spread) }
    func updateNSView(_ view: Band, context: Context) {}

    final class Band: NSView {
        private let band = CAGradientLayer()

        init(strength: Double, spread: Double) {
            super.init(frame: .zero)
            let clear = NSColor(white: 1, alpha: 0).cgColor
            band.colors = [clear, NSColor(white: 1, alpha: strength).cgColor, clear]
            band.locations = [0.5 - spread, 0.5, 0.5 + spread].map { NSNumber(value: $0) }
            layer = band
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }  // the metal underneath drags the window
        override func viewDidMoveToWindow() {
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(slide), name: NSWindow.didMoveNotification, object: window)
            slide()
        }
        @objc private func slide() {
            guard let window, let screen = window.screen else { return }
            let shift = 0.5 - (window.frame.midX - screen.frame.minX) / screen.frame.width
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            band.startPoint = CGPoint(x: shift, y: 1 - shift)
            band.endPoint = CGPoint(x: 1 + shift, y: -shift)
            CATransaction.commit()
        }
    }
}

/// The player picked in Settings.
struct DeviceView: View {
    let model: PlayerModel
    var body: some View { model.player.view(model).environment(\.screenStyle, model.player.screen) }
}

/// A body's front. Light comes from above, and the bottom edge curves away from it.
struct Metal: View {
    let finish: Finish, corner: Double
    /// How far the front curves away at the sides.
    var sides = 0.0

    var body: some View {
        let shell = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack {
            LinearGradient(stops: zip(finish.body, [0, 0.5, 0.9, 1]).map { .init(color: $0, location: $1) }, startPoint: .top, endPoint: .bottom)
            if sides > 0 {
                HStack {
                    LinearGradient(colors: [.black.opacity(0.2), .clear], startPoint: .leading, endPoint: .trailing).frame(width: sides)
                    Spacer()
                    LinearGradient(colors: [.clear, .black.opacity(0.2)], startPoint: .leading, endPoint: .trailing).frame(width: sides)
                }
            }
            grain.opacity(finish.shine)
        }
        .clipShape(shell)
        .overlay { shell.strokeBorder(vertical(finish.edge), lineWidth: 0.75) }
        .contentShape(shell)
    }
}

/// The screen, set below the metal under a sheet of glass.
struct Display: View {
    let model: PlayerModel
    /// The glass beside, and above and below the screen.
    var border = CGSize(width: 4, height: 4)

    var body: some View {
        let glass = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
        ScreenView(model: model)
            .frame(width: model.layout.size.width, height: model.layout.size.height)
            .overlay { Rectangle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5).blur(radius: 1.5).allowsHitTesting(false) }
            .clipShape(.rect(cornerRadius: 1.5))
            .padding(.horizontal, border.width).padding(.vertical, border.height)
            .background(ScreenColor.frame, in: glass)
            .overlay { Gleam(strength: 0.12, spread: 0.15).clipShape(glass).allowsHitTesting(false) }
            // The cut edge of the metal: shaded above, catching light below.
            .overlay { glass.inset(by: -0.5).stroke(vertical(.black.opacity(0.65), .white.opacity(0.85 * model.color.finish.shine)), lineWidth: 1).allowsHitTesting(false) }
    }
}

extension View {
    /// Puts the Hold switch on the edge of a player's body.
    func holdSwitch(_ model: PlayerModel, leading: Double, width: Double) -> some View {
        let edge = model.player.hold, corner: Alignment = edge == .top ? .topLeading : .bottomLeading
        return padding(edge == .top ? .top : .bottom, HoldSwitch.lip)
            .background(alignment: corner) { HoldSwitch(isOn: model.isLocked, finish: model.color.finish, edge: edge, width: width).padding(.leading, leading) }
            // Easier to hit than the four points you see.
            .overlay(alignment: corner) {
                Color.clear.frame(width: width + 12, height: 12).contentShape(.rect).padding(.leading, leading)
                    .onTapGesture { model.isLocked.toggle() }
                    .help(model.isLocked ? "Hold is on" : "Hold: switches the wheel and buttons off")
                    .accessibilityRepresentation { Toggle("Hold", isOn: Bindable(model).isLocked) }
            }
    }
}

/// The switch on the edge, seen from the front. Sliding it right uncovers an orange bar.
struct HoldSwitch: View {
    /// It sticks out of the edge by this much.
    static let lip = 4.0
    let isOn: Bool
    let finish: Finish
    var edge = VerticalEdge.top
    let width: Double

    var body: some View {
        let isTop = edge == .top, metal = Alignment(horizontal: .leading, vertical: isTop ? .bottom : .top), tip = isTop ? 1.5 : 0, foot = 1.5 - tip
        ZStack(alignment: metal) {
            ScreenColor.hold.frame(width: 14, height: 2.5).opacity(isOn ? 1 : 0)
            UnevenRoundedRectangle(topLeadingRadius: tip, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: tip)
                .fill(vertical(finish.body[isTop ? 0 : 2], finish.body[3]))
                .strokeBorder(vertical(finish.edge), lineWidth: 0.75)
                .frame(width: width, height: Self.lip + 1)  // reaches behind the metal
                .offset(x: isOn ? 9 : 0)
        }
        .frame(height: Self.lip + 1, alignment: metal)
        .animation(.easeOut(duration: 0.12), value: isOn)
    }
}

struct WheelView: View {
    let model: PlayerModel, size: Double
    /// The centre button, as a share of the wheel.
    var hub = WheelGeometry.hub
    /// How large the lettering is, next to the classic's, and how far from the wheel's edge.
    var lettering = 1.0, inset = 14.0
    /// Turned a quarter to the left, with the player.
    var lies = false
    private var finish: Finish { model.color.finish }
    @State private var held: WheelButton?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Which way the wheel rocks: toward the side being pressed.
    private var tilt: (x: Double, y: Double) {
        switch held {
        case .menu: (0, -1)
        case .playPause: (0, 1)
        case .previous: (-1, 0)
        case .next: (1, 0)
        case .select, nil: (0, 0)
        }
    }

    var body: some View {
        ZStack {
            // The groove around the wheel, in shadow at the top.
            Circle().inset(by: -1).fill(vertical(.black.opacity(0.85), .black.opacity(0.25)))
            Circle().inset(by: -1.25).stroke(vertical(.black.opacity(0.15), .white.opacity(0.75 * finish.shine)), lineWidth: 0.75)
            wheel.rotation3DEffect(.degrees(held == nil || held == .select || reduceMotion ? 0 : 5), axis: (x: -tilt.y, y: tilt.x, z: 0), perspective: 0.6)
                .animation(held == nil ? .spring(duration: 0.28, bounce: 0.35) : .easeOut(duration: 0.06), value: held)
                .rotationEffect(.degrees(lies ? -90 : 0))
            WheelInput(hub: hub, lies: lies, onTurn: { model.spin($0) }, onPress: model.press, onHold: { held = $0 }, onLongPress: model.hold)
        }
        .frame(width: size, height: size)
        .accessibilityRepresentation {
            VStack {
                Button("Select") { model.press(.select) }
                    .accessibilityValue(model.highlightedName)
                    .accessibilityAction(named: "More") { _ = model.hold(.select) }
                    .accessibilityAdjustableAction { model.turn($0 == .increment ? 1 : -1) }
                Button("Menu") { model.press(.menu) }
                Button("Previous") { model.press(.previous) }
                Button(model.nowPlaying?.isPlaying == true && model.highlighted?.plays == nil ? "Pause" : "Play") { model.press(.playPause) }
                    .accessibilityAction(named: "Switch Off") { _ = model.hold(.playPause) }
                Button("Next") { model.press(.next) }
            }
        }
    }

    private var wheel: some View {
        ZStack {
            Circle().fill(vertical(finish.wheel)
                .shadow(.inner(color: .black.opacity(0.28), radius: 1.5, y: 1)))
            // The pressed side dips out of the light.
            Circle().fill(LinearGradient(colors: [.black.opacity(0.16), .clear], startPoint: UnitPoint(x: 0.5 + tilt.x / 2, y: 0.5 + tilt.y / 2), endPoint: .center))
                .opacity(tilt == (0, 0) ? 0 : 1)
            Group {
                Text("MENU").font(.custom("Helvetica Neue", fixedSize: 10 * lettering).weight(.medium)).kerning(0.5 * lettering).offset(y: inset - size / 2)
                Image(systemName: "backward.end.alt.fill").offset(x: inset + 3 - size / 2)
                Image(systemName: "forward.end.alt.fill").offset(x: size / 2 - inset - 3)
                HStack(spacing: 3.5 * lettering) { Image(systemName: "play.fill"); Image(systemName: "pause.fill") }.offset(y: size / 2 - inset)
            }
            .font(.system(size: 9 * lettering, weight: .regular))
            .foregroundStyle(finish.labels)
            button.frame(width: size * hub, height: size * hub)
        }
    }

    /// Same metal as the body, but dished, so the light falls the other way.
    private var button: some View {
        let down = held == .select
        return ZStack {
            Circle().fill(vertical(.black.opacity(0.6), .black.opacity(0.3)))
            Circle().inset(by: 0.75).fill(vertical(finish.button)
                .shadow(.inner(color: .black.opacity(down ? 0.55 : 0.22), radius: down ? 5 : 2, y: down ? 2.5 : 1)))
            grain.opacity(finish.shine).clipShape(Circle().inset(by: 0.75))
            Circle().inset(by: -0.5).stroke(vertical(.clear, .white.opacity(0.9 * finish.shine)), lineWidth: 0.75)
        }
        .scaleEffect(down && !reduceMotion ? 0.975 : 1)
    }
}

/// The song's cover, or a grey note when it has none.
struct CoverView: View {
    let image: NSImage?
    var note = 38.0

    var body: some View {
        if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
        else {
            vertical(ScreenColor.noCover)
                .overlay { Image(systemName: "music.note").font(.system(size: note, weight: .medium)).foregroundStyle(ScreenColor.noCoverNote) }
        }
    }
}

struct ScreenView: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The top menus give half the screen to the current cover.
    private var isSplit: Bool { model.layout == .classic && (model.path.screen == .main || model.path.screen == .music) && !model.extras.isCovering }
    /// The Tall has them below its main menu.
    private var hasPanel: Bool { model.layout == .tall(panel: true) && model.path.screen == .main && !model.extras.isCovering }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                // An alarm or the lock needs its title, also over a video.
                if !model.isFullScreen || model.extras.isCovering { TitleBar(model: model, isSplit: isSplit) }
                Group {
                    switch model.path.screen {
                    case .nowPlaying where model.isFullScreen: TallNowPlaying(model: model)
                    case .nowPlaying where model.bar == .lyrics: LyricsView(model: model)
                    case .nowPlaying: NowPlayingView(model: model)
                    case .volumeLimit: VolumeLimitView(model: model)
                    case .media(let screen): MediaView(model: model, screen: screen)
                    case .extra(let extra): ExtraView(model: model, extra: extra)
                    case _ where model.path.isCoverFlow && !model.library.albums.isEmpty: CoverFlowView(model: model)
                    default: MenuView(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .overlay { ExtraCover(model: model) }
                .id(model.path.pages)
                .transition(reduceMotion ? .identity : .push(from: model.goingBack ? .leading : .trailing))
                .clipped()
                if hasPanel { PreviewPanel(model: model).transition(reduceMotion ? .identity : .move(edge: .bottom)) }
            }
            if isSplit {
                MenuCover(model: model)
                    // The menu sits above the cover and casts a shadow on it.
                    .overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 9) }
                    .accessibilityHidden(true)
                    .transition(reduceMotion ? .identity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.path.pages)
        .foregroundStyle(.black)
        .background(ScreenColor.background)
        .overlay {
            if let letter = model.letter {
                Text(letter).font(.custom("Helvetica Neue", fixedSize: 40).weight(.bold)).foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: 9))
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .bottom) { if model.isTyping { SearchBar(model: model).padding(.bottom, 15) } }
        .overlay {
            if let popup = model.popup { if model.layout.isTall { TallPopup(model: model, popup: popup) } else { PopupView(model: model, popup: popup) } }
        }
        .overlay { ScreenShade(model: model) }
        .overlay(alignment: .bottom) {
            if let message = model.message {
                model.label(message, 11).foregroundStyle(.white).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(.black.opacity(0.82))
            }
        }
        .environment(\.layout, model.layout)
    }
}

/// The menu's title, then Hold, play and battery. Like the original's, but two points taller so the letters fit.
struct TitleBar: View {
    nonisolated static let height = 16.0
    let model: PlayerModel, isSplit: Bool
    /// The time needs the space beside the title.
    private var isCentered: Bool { model.player.screen.centersNowPlaying && model.path.screen == .nowPlaying && !model.extras.isCovering && !model.extras.clocks.inTitle }

    var body: some View {
        // Tight, so that half a screen fits "Jogwheel" and all three icons.
        HStack(spacing: 1.5) {
            if isCentered { Spacer(minLength: 0) } else { TitleText(model: model, title: model.title, isSplit: isSplit) }
            if model.isLocked { Image(systemName: "lock.fill").font(.system(size: 8.5)).frame(width: 7).foregroundStyle(ScreenColor.icon).accessibilityLabel("Hold is on") }
            if let now = model.nowPlaying {
                Image(systemName: now.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 9)).frame(width: 7.5)
                    .foregroundStyle(RadialGradient(colors: model.player.screen.playIcon, center: .center, startRadius: 0, endRadius: 6))
                    .accessibilityLabel(now.isPlaying ? "Playing" : "Paused")
            }
            BatteryIcon(battery: model.power.battery)
        }
        .padding(.leading, 5).padding(.trailing, 2.5)
        .frame(height: Self.height)
        .overlay { if isCentered { model.label(model.title, 11) } }
        .background(vertical(model.player.screen.titleBar))
        .overlay(alignment: .bottom) { ScreenColor.titleLine.frame(height: 0.5) }
    }
}

/// An album's cover, at the left edge of its row.
private struct RowCover: View {
    let song: Track, covers: SmallCovers
    @Environment(\.layout) private var layout

    var body: some View {
        CoverView(image: covers.images[song] ?? nil, note: 18)
            .frame(width: layout.coverHeight, height: layout.coverHeight).clipped()
            .task(id: song) {
                // Rows that fly past while the wheel spins aren't worth reading a file for.
                try? await Task.sleep(for: .milliseconds(80))
                if !Task.isCancelled { await covers.load(song) }
            }
            .accessibilityHidden(true)
    }
}

/// Behind the selected row.
struct RowHighlight: View {
    @Environment(\.screenStyle) private var style
    var body: some View {
        vertical(style.highlight)
            .overlay(alignment: .top) { style.highlightLines[0].frame(height: 0.5) }
            .overlay(alignment: .bottom) { style.highlightLines[1].frame(height: 0.5) }
    }
}

/// A pale symbol where other rows have a cover, as in the iPod's search results.
private struct RowIcon: View {
    let name: String
    @Environment(\.layout) private var layout

    var body: some View {
        vertical(ScreenColor.rowIcon[0], ScreenColor.rowIcon[1]).frame(width: layout.coverHeight, height: layout.coverHeight)
            .overlay { Image(systemName: name).font(.system(size: 18, weight: .medium)).foregroundStyle(ScreenColor.rowIcon[2]) }
            .accessibilityHidden(true)
    }
}

struct MenuView: View {
    let model: PlayerModel

    var body: some View {
        let rows = model.rows, selected = model.path.selected, fits = model.path.fits, height = rows.first?.isTall == true ? model.layout.coverHeight : model.layout.rowHeight(on: model.path.screen)
        let first = model.path.top(of: rows.count)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(first..<min(first + fits, rows.count), id: \.self) { i in
                let row = rows[i], on = i == selected && !model.isTyping
                HStack(spacing: 0) {
                    if row.isTall {
                        Group { if let song = row.cover { RowCover(song: song, covers: model.covers) } else { RowIcon(name: row.icon!) } }
                            .padding(.leading, -5).padding(.trailing, 7)
                        VStack(alignment: .leading, spacing: 0) {
                            model.label(row.title)
                            if !row.detail.isEmpty { model.label(row.detail, 11, .regular).opacity(on ? 1 : 0.6) }
                        }
                        .lineLimit(1)
                    } else { model.label(row.title).lineLimit(1).minimumScaleFactor(model.layout.isTall && row.opens && !row.detail.isEmpty ? 0.8 : 1).layoutPriority(1) }
                    Spacer(minLength: 5)
                    if !row.detail.isEmpty, !row.isTall {
                        // Short ones stay whole next to a long title, rather than shrink to "S…".
                        let short = row.detail.count < 12
                        model.label(row.detail, 11).lineLimit(1).fixedSize(horizontal: short, vertical: false)
                            .frame(minWidth: short ? nil : 26, alignment: .trailing).opacity(on ? 1 : 0.6)
                    }
                    // Hidden rather than removed, so the text beside it stays put.
                    if row.opens { Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).padding(.leading, 4).opacity(on ? 1 : 0) }
                }
                .padding(.horizontal, 5)
                .frame(height: height)
                .foregroundStyle(on ? .white : .black)
                .background {
                    if on {
                        RowHighlight()
                    } else if row.isTall {
                        Color.clear.overlay(alignment: .bottom) { ScreenColor.rowLine.frame(height: 0.5) }
                    }
                }
                .contentShape(.rect)
                .onTapGesture { model.click(i) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            if let note = model.note, rows.count < fits {
                model.label(note, 11).foregroundStyle(ScreenColor.quietText).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 5).padding(.top, 7)
            }
        }
        // Leave the scroll bar its own strip, so it never covers a row.
        .padding(.trailing, rows.count > fits ? 8 : 0)
        .overlay(alignment: .topTrailing) {
            if rows.count > fits {
                let track = Double(fits) * height, bar = max(14, track * Double(fits) / Double(rows.count))
                ZStack(alignment: .top) {
                    ScreenColor.scrollTrack
                    Capsule().fill(vertical(model.player.screen.highlight)).frame(width: 6, height: bar)
                        .offset(y: (track - bar) * Double(first) / Double(rows.count - fits))
                }
                .frame(width: 8, height: track)
            }
        }
    }
}

struct NowPlayingView: View {
    private static let side = 92.0  // of the cover
    let model: PlayerModel

    var body: some View {
        if let now = model.nowPlaying {
            VStack(spacing: 0) {
                HStack(spacing: 9) {
                    cover
                    VStack(alignment: .leading, spacing: 1.5) {
                        model.label(now.title).lineLimit(2)
                        Group {
                            model.label(now.artist, 10.5)
                            model.label(now.album, 10.5)
                            if model.active == .files, model.files.rating > 0 { RatingStars(rating: model.files.rating) }
                            if !now.sequence.isEmpty { model.label(now.sequence, 10.5) }
                        }
                        .lineLimit(1).foregroundStyle(ScreenColor.quietText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 12)
                Spacer(minLength: 0)
                Group {
                    switch model.bar {
                    case .volume: volumeBar(model.volume ?? 0, limit: model.active == .files ? model.files.volumeLimit : 100)
                    case .shuffle: shuffleSlider
                    case .rating: RatingBar(rating: model.files.rating)
                    case .progress, .position, .lyrics: progress(now)
                    }
                }
                .frame(height: 24)
            }
            .padding(.horizontal, 7).padding(.bottom, 8)
            .overlay(alignment: .topTrailing) { if model.active == .files, model.files.song?.isBook != true { modes } }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                model.label("Nothing playing")
                model.label(model.emptyReason, 11).foregroundStyle(ScreenColor.quietText).fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// Turned a little to the side, over its reflection on a glossy floor.
    private var cover: some View {
        let picture = CoverView(image: model.artwork).frame(width: Self.side, height: Self.side).clipped()
        return picture
            .overlay(alignment: .bottom) {
                picture.scaleEffect(y: -1).offset(y: Self.side)
                    .mask(alignment: .bottom) { vertical(.black.opacity(0.4), .clear).frame(height: 18).offset(y: 18) }
            }
            .rotation3DEffect(.degrees(10), axis: (x: 0, y: 1, z: 0), perspective: 0.7)
            .accessibilityHidden(true)
    }

    /// Shuffle and repeat, when they are on.
    private var modes: some View {
        HStack(spacing: 4) {
            if model.files.shuffle != .off { Image(systemName: "shuffle").accessibilityLabel("Shuffle: \(model.files.shuffle.title)") }
            if model.files.repeatMode != .off {
                Image(systemName: model.files.repeatMode == .one ? "repeat.1" : "repeat").accessibilityLabel("Repeat: \(model.files.repeatMode.title)")
            }
        }
        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(ScreenColor.icon)
        .padding(.top, 3).padding(.trailing, 4)
    }

    private func progress(_ now: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let position = model.scrubTarget ?? now.position(at: time.date)
            HStack(spacing: 6) {
                model.label(clock(position), 10.5).frame(minWidth: 28, alignment: .trailing)
                if now.duration > 0 {
                    bar(position / now.duration, marker: model.bar == .position || model.scrubTarget != nil)
                    model.label("-" + clock(now.duration - position), 10.5).frame(minWidth: 32, alignment: .leading)
                } else { Spacer() }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue("\(clock(position)) of \(clock(now.duration))")
        }
    }

    /// Glass over blue, with a faint reflection below.
    private func bar(_ share: Double, marker: Bool = false, limit: Double = 1) -> some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .topLeading) {
                glass(ScreenColor.bar).border(ScreenColor.barLine, width: 0.5)
                glass(model.player.screen.barFill).frame(width: filled)
                vertical(model.player.screen.barReflection, ScreenColor.background).frame(width: filled, height: 6).offset(y: g.size.height)
                // The diamond means the wheel is moving through the song.
                if marker {
                    Rectangle().fill(.white).stroke(model.player.screen.highlight[2], lineWidth: 1.5).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45)).offset(x: filled - 4, y: 0.5)
                }
                if limit < 1 { Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8)).frame(width: 10).offset(x: g.size.width * limit - 5, y: -10) }
            }
        }
        .frame(height: 9)
    }

    /// The triangle marks the volume limit.
    func volumeBar(_ volume: Int, limit: Int) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.fill").frame(width: 28, alignment: .trailing)
            bar(Double(volume) / 100, limit: Double(limit) / 100)
            Image(systemName: "speaker.wave.3.fill").frame(width: 32, alignment: .leading)
        }
        .font(.system(size: 10)).foregroundStyle(ScreenColor.quietText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume").accessibilityValue(limit < 100 ? "\(volume) percent, limited to \(limit)" : "\(volume) percent")
    }

    private var shuffleSlider: some View {
        HStack(spacing: 6) {
            Image(systemName: "shuffle").font(.system(size: 11, weight: .bold)).accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(ShuffleMode.allCases, id: \.self) { mode in
                    let picked = model.files.shuffle == mode
                    model.label(mode.title, 11)
                        .foregroundStyle(picked ? .white : .black)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background { if picked { vertical(model.player.screen.highlight) } else { glass(ScreenColor.bar) } }
                }
            }
            .frame(height: 17)
            .border(ScreenColor.barLine, width: 0.5)
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Shuffle").accessibilityValue(model.files.shuffle.title)
    }
}
