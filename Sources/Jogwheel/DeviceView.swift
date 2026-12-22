import SwiftUI

// An iPod classic (6th generation, silver), drawn from scratch. The real body is 103.5 x 61.8 mm with a
// 2.5-inch 4:3 screen, a wheel 61% of the body's width, and equal margins beside and above the screen.
// How light falls on it was measured from photos: https://commons.wikimedia.org/wiki/File:IPod_Classic_6th_Generation_120_GB_-_front.jpg

extension Color {
    // Sky blue, a little deeper than the original's so that white text has about 3:1 contrast.
    static let highlightTop = Color(red: 0.25, green: 0.65, blue: 0.92)
    static let highlightBottom = Color(red: 0.04, green: 0.44, blue: 0.78)
}

private func face(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .custom("Helvetica Neue", fixedSize: size).weight(weight) }
private func vertical(_ top: Color, _ bottom: Color) -> LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom) }

/// Blasted aluminium's fine sparkle: light and dark specks, made once and tiled.
private let grain: Image = {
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

private func across(_ greys: [(at: Double, white: Double)]) -> LinearGradient {
    LinearGradient(stops: greys.map { .init(color: Color(white: $0.white), location: $0.at) }, startPoint: .leading, endPoint: .trailing)
}

/// A soft diagonal band of reflected light. It slides as the player is moved across the desktop, like light on real metal and glass.
/// Core Animation draws it, because redrawing the metal for every step of a drag took a whole processor core.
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

struct DeviceView: View {
    static let size = CGSize(width: 275, height: 460)
    let model: PlayerModel

    var body: some View {
        ZStack(alignment: .top) {
            window.padding(.top, 20)
            WheelView(model: model).frame(width: WheelView.size, height: WheelView.size).padding(.top, 241)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background { metal.gesture(WindowDragGesture()) }
    }

    /// Light comes from the left. The faces curve away at every edge, and the far one catches a thin rim of light.
    private var metal: some View {
        let shell = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return ZStack {
            across([(0, 0.90), (0.015, 0.95), (0.05, 0.945), (0.08, 0.905), (0.12, 0.875), (0.2, 0.845), (0.3, 0.81), (0.45, 0.76), (0.6, 0.71),
                    (0.75, 0.665), (0.88, 0.63), (0.93, 0.625), (0.96, 0.67), (0.98, 0.75), (1, 0.72)])
            LinearGradient(stops: [.init(color: .black.opacity(0.32), location: 0), .init(color: .black.opacity(0.20), location: 0.025), .init(color: .black.opacity(0), location: 0.085),
                                   .init(color: .black.opacity(0), location: 0.88), .init(color: .black.opacity(0.13), location: 0.955), .init(color: .black.opacity(0.36), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            Gleam(strength: 0.24, spread: 0.26)
            grain
        }
        .clipShape(shell)
        .overlay { shell.strokeBorder(vertical(.white.opacity(0.45), .black.opacity(0.35)), lineWidth: 0.75) }
        .contentShape(shell)
    }

    /// The display, set below the metal under a sheet of glass.
    private var window: some View {
        let glass = RoundedRectangle(cornerRadius: 5.5, style: .continuous)
        return ScreenView(model: model)
            .frame(width: ScreenView.size.width, height: ScreenView.size.height)
            .overlay { Rectangle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5).blur(radius: 1.5).allowsHitTesting(false) }
            .clipShape(.rect(cornerRadius: 1.5))
            .padding(4)
            .background(Color(white: 0.055), in: glass)
            .overlay { Gleam(strength: 0.12, spread: 0.15).clipShape(glass).allowsHitTesting(false) }
            // The cut edge of the metal: shaded above, catching light below.
            .overlay { glass.inset(by: -0.5).stroke(vertical(.black.opacity(0.65), .white.opacity(0.85)), lineWidth: 1).allowsHitTesting(false) }
    }
}

struct WheelView: View {
    static let size = 168.0
    let model: PlayerModel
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
            Circle().inset(by: -1.25).stroke(vertical(.black.opacity(0.15), .white.opacity(0.75)), lineWidth: 0.75)
            wheel.rotation3DEffect(.degrees(held == nil || held == .select || reduceMotion ? 0 : 5), axis: (x: -tilt.y, y: tilt.x, z: 0), perspective: 0.6)
                .animation(held == nil ? .spring(duration: 0.28, bounce: 0.35) : .easeOut(duration: 0.06), value: held)
            WheelInput(onTurn: model.spin, onPress: model.press, onHold: { held = $0 })
        }
        .accessibilityRepresentation {
            VStack {
                Button("Select") { model.press(.select) }
                    .accessibilityValue(model.path.screen == .nowPlaying ? "" : model.rows.indices.contains(model.path.selected) ? model.rows[model.path.selected].title : "")
                    .accessibilityAdjustableAction { model.turn($0 == .increment ? 1 : -1) }
                Button("Menu") { model.press(.menu) }
                Button("Previous") { model.press(.previous) }
                Button(model.nowPlaying?.isPlaying == true ? "Pause" : "Play") { model.press(.playPause) }
                Button("Next") { model.press(.next) }
            }
        }
    }

    private var wheel: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.985), Color(white: 0.905)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .shadow(.inner(color: .black.opacity(0.28), radius: 1.5, y: 1)))
            // The pressed side dips out of the light.
            Circle().fill(LinearGradient(colors: [.black.opacity(0.16), .clear], startPoint: UnitPoint(x: 0.5 + tilt.x / 2, y: 0.5 + tilt.y / 2), endPoint: .center))
                .opacity(tilt == (0, 0) ? 0 : 1)
            Group {
                Text("MENU").font(face(10, .medium)).kerning(0.5).offset(y: -70)
                Image(systemName: "backward.end.alt.fill").offset(x: -67)
                Image(systemName: "forward.end.alt.fill").offset(x: 67)
                HStack(spacing: 3.5) { Image(systemName: "play.fill"); Image(systemName: "pause.fill") }.offset(y: 70)
            }
            .font(.system(size: 9, weight: .regular))
            .foregroundStyle(Color(red: 0.47, green: 0.50, blue: 0.53))
            hub.frame(width: Self.size * WheelGeometry.hub, height: Self.size * WheelGeometry.hub)
        }
    }

    /// Same metal as the body, but dished, so the light falls the other way.
    private var hub: some View {
        let down = held == .select
        return ZStack {
            Circle().fill(vertical(.black.opacity(0.6), .black.opacity(0.3)))
            Circle().inset(by: 0.75).fill(LinearGradient(colors: [Color(white: 0.73), Color(white: 0.83)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .shadow(.inner(color: .black.opacity(down ? 0.55 : 0.22), radius: down ? 5 : 2, y: down ? 2.5 : 1)))
            grain.clipShape(Circle().inset(by: 0.75))
            Circle().inset(by: -0.5).stroke(vertical(.clear, .white.opacity(0.9)), lineWidth: 0.75)
        }
        .scaleEffect(down && !reduceMotion ? 0.975 : 1)
    }
}

/// The song's cover, or a grey note when it has none.
struct CoverView: View {
    let image: NSImage?

    var body: some View {
        if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
        else {
            vertical(Color(white: 0.96), Color(white: 0.80))
                .overlay { Image(systemName: "music.note").font(.system(size: 38, weight: .medium)).foregroundStyle(Color(white: 0.62)) }
        }
    }
}

/// The main menu's cover. It is wider than its half of the screen, so it drifts slowly across.
private struct DriftingCover: View {
    let image: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group { if let image, !reduceMotion { Drift(image: image) } else { CoverView(image: image) } }
            .frame(width: ScreenView.size.width / 2, height: ScreenView.size.height).clipped()
    }

    /// Core Animation moves the picture, so the app does no work per frame. SwiftUI's own animation took a whole processor core.
    private struct Drift: NSViewRepresentable {
        let image: NSImage

        func makeNSView(context: Context) -> NSView {
            let view = NSView(), picture = CALayer(), side = ScreenView.size.height, half = side / 2
            view.wantsLayer = true
            picture.contents = image
            picture.contentsGravity = .resizeAspectFill
            picture.minificationFilter = .trilinear
            picture.masksToBounds = true
            picture.frame = CGRect(x: ScreenView.size.width / 2 - side, y: 0, width: side, height: side)
            // ponytail: one pass, then rest, so an idle player costs nothing. Repeat it if people want it to keep going.
            let drift = CABasicAnimation(keyPath: "position.x")
            drift.fromValue = half
            drift.duration = 16
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            picture.add(drift, forKey: "drift")
            view.layer?.addSublayer(picture)
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

struct ScreenView: View {
    static let size = CGSize(width: 226, height: 170)  // 4:3, like the 320 x 240 original
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text(model.path.screen.title).font(face(12, .bold)).lineLimit(1)
                    Spacer()
                    if let now = model.nowPlaying {
                        Image(systemName: now.isPlaying ? "play.fill" : "pause.fill").font(.system(size: 9))
                            .foregroundStyle(vertical(.highlightTop, .highlightBottom))
                            .accessibilityLabel(now.isPlaying ? "Playing" : "Paused")
                    }
                }
                .padding(.horizontal, 5)
                .frame(height: 19.5)
                .background(vertical(Color(white: 0.98), Color(white: 0.78)))
                .overlay(alignment: .bottom) { Color(white: 0.6).frame(height: 0.5) }
                Group {
                    if model.path.screen == .nowPlaying { NowPlayingView(model: model) } else { MenuView(model: model) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(model.path.stack)
                .transition(reduceMotion ? .identity : .push(from: model.goingBack ? .leading : .trailing))
                .clipped()
            }
            // The main menu gives half the screen to the current cover.
            if model.path.screen == .main {
                DriftingCover(image: model.artwork).id(model.artwork)
                    // The menu sits above the cover and casts a shadow on it.
                    .overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 9) }
                    .accessibilityHidden(true)
                    .transition(reduceMotion ? .identity : .move(edge: .trailing))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.path.stack)
        .foregroundStyle(.black)
        .background(vertical(.white, Color(white: 0.94)))
        .overlay(alignment: .bottom) {
            if let message = model.message {
                Text(message).font(face(11)).foregroundStyle(.white).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(.black.opacity(0.82))
            }
        }
    }
}

struct MenuView: View {
    static let fits = 7, rowHeight = 21.5
    let model: PlayerModel

    var body: some View {
        let rows = model.rows, selected = model.path.selected
        let first = MenuPath.firstVisible(selected: selected, count: rows.count, fits: Self.fits)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(first..<min(first + Self.fits, rows.count), id: \.self) { i in
                let row = rows[i], on = i == selected
                HStack(spacing: 0) {
                    Text(row.title).font(face(12.5, .bold)).lineLimit(1).layoutPriority(1)
                    Spacer(minLength: 5)
                    if !row.detail.isEmpty { Text(row.detail).font(face(11)).lineLimit(1).frame(minWidth: 26, alignment: .trailing).opacity(on ? 1 : 0.6) }
                    // Hidden rather than removed, so the text beside it stays put.
                    if row.opens { Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).padding(.leading, 4).opacity(on ? 1 : 0) }
                }
                .padding(.horizontal, 5)
                .frame(height: Self.rowHeight)
                .foregroundStyle(on ? .white : .black)
                .background {
                    if on {
                        vertical(.highlightTop, .highlightBottom)
                            .overlay(alignment: .top) { Color.white.opacity(0.35).frame(height: 0.5) }
                            .overlay(alignment: .bottom) { Color.black.opacity(0.22).frame(height: 0.5) }
                    }
                }
                .contentShape(.rect)
                .onTapGesture { model.move(to: i); model.press(.select) }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            if let note = model.note, rows.count < Self.fits {
                Text(note).font(face(11.5)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 5).padding(.top, 7)
            }
        }
        // Leave the scroll bar its own strip, so it never covers a row.
        .padding(.trailing, rows.count > Self.fits ? 8 : 0)
        .overlay(alignment: .topTrailing) {
            if rows.count > Self.fits {
                let track = Double(Self.fits) * Self.rowHeight, bar = max(14, track * Double(Self.fits) / Double(rows.count))
                ZStack(alignment: .top) {
                    Color(white: 0.9)
                    Capsule().fill(vertical(.highlightTop, .highlightBottom)).frame(width: 6, height: bar)
                        .offset(y: (track - bar) * Double(first) / Double(rows.count - Self.fits))
                }
                .frame(width: 8, height: track)
            }
        }
    }
}

struct NowPlayingView: View {
    let model: PlayerModel

    var body: some View {
        if let now = model.nowPlaying {
            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 11) {
                    let cover = CoverView(image: model.artwork).frame(width: 80, height: 80).clipped()
                    cover
                        .overlay(alignment: .bottom) {
                            // Reflection on the glossy "floor" under the cover.
                            cover.scaleEffect(y: -1).offset(y: 80)
                                .mask(alignment: .bottom) { vertical(.black.opacity(0.35), .clear).frame(height: 14).offset(y: 14) }
                        }
                        .rotation3DEffect(.degrees(14), axis: (x: 0, y: 1, z: 0), perspective: 0.7)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(now.title).font(face(14, .bold)).lineLimit(3)
                        Text(now.artist).font(face(12)).lineLimit(2)
                        Text(now.album).font(face(11)).lineLimit(1).opacity(0.65)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 9)
                Spacer(minLength: 6)
                if model.isScrubbing || model.volume == nil || model.scrubTarget != nil { progress(now) }
                else if let volume = model.volume { VStack(spacing: 7) { progress(now); volumeBar(volume) } }
            }
            .padding(.horizontal, 9).padding(.bottom, 8)
        } else {
            VStack(alignment: .leading, spacing: 5) {
                Text("Nothing playing").font(face(15, .bold))
                Text(model.emptyReason).font(face(12)).opacity(0.8).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func progress(_ now: NowPlaying) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            let position = model.scrubTarget ?? now.position(at: time.date)
            HStack(spacing: 7) {
                Text(clock(position)).frame(minWidth: 30, alignment: .leading)
                if now.duration > 0 {
                    bar(position / now.duration, marker: model.isScrubbing || model.scrubTarget != nil)
                    Text("-" + clock(now.duration - position)).frame(minWidth: 34, alignment: .trailing)
                } else { Spacer() }
            }
            .font(face(11, .semibold))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position")
            .accessibilityValue("\(clock(position)) of \(clock(now.duration))")
        }
    }

    private func bar(_ share: Double, marker: Bool = false) -> some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .leading) {
                Rectangle().fill(vertical(Color(white: 0.80), Color(white: 0.95)))
                Rectangle().fill(vertical(.highlightTop, .highlightBottom)).frame(width: filled)
                Rectangle().strokeBorder(Color(white: 0.55), lineWidth: 0.5)
                // The diamond means the wheel is moving through the song.
                if marker {
                    Rectangle().fill(.white).stroke(Color.highlightBottom, lineWidth: 1.5).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45)).offset(x: filled - 4)
                }
            }
        }
        .frame(height: 8)
    }

    private func volumeBar(_ volume: Int) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).frame(minWidth: 30, alignment: .leading)
            bar(Double(volume) / 100)
            Text("\(volume)").font(face(11, .semibold)).frame(minWidth: 34, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Volume").accessibilityValue("\(volume) percent")
    }
}
