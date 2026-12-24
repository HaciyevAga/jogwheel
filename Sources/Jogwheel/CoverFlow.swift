import Observation
import SwiftUI

// Cover Flow. Its sizes are measured from photos of a real iPod classic, which docs/superpowers/specs/2026-12-23-sixth-gen-screens-design.md links to.

/// Where a cover stands. Zero is the middle, 1 the first on the right; fractions are on the way.
nonisolated struct CoverPlace {
    static let side = 90.0
    /// Below the title. The Tall's guide has its covers a little lower.
    static func top(_ layout: ScreenLayout) -> Double { layout == .side ? 17 : 12 }
    /// How far the eye is from the screen. It looks at the middle of the whole screen.
    static let eye = 160.0
    /// Covers further away than this are behind others or outside the screen.
    static let reach = 4.5

    /// Of the edge that stays in front, from the middle of the screen. The other edge points away from the viewer.
    let hinge: Double
    /// Degrees. Positive turns the left side of the screen's covers.
    let angle: Double

    init(_ distance: Double) {
        let far = abs(distance), turned = min(far, 1), sign = distance < 0 ? -1.0 : 1.0
        // The bulge keeps two covers apart while they swap places.
        hinge = sign * (Self.side / 2 + 29 * turned + 8 * sin(.pi * turned) + 20 * max(0, far - 1))
        angle = -sign * 85 * turned
    }

    var transform: CATransform3D {
        let edge = hinge < 0 ? -Self.side / 2 : Self.side / 2
        let turned = CATransform3DConcat(CATransform3DMakeTranslation(-edge, 0, 0), CATransform3DMakeRotation(angle * .pi / 180, 0, 1, 0))
        return CATransform3DConcat(turned, CATransform3DMakeTranslation(hinge, 0, 0))
    }

    /// The album at a place on the screen, counted from the middle one.
    static func album(at x: Double) -> Int {
        let far = abs(x)
        return (x < 0 ? -1 : 1) * (far <= side / 2 ? 0 : far <= 74 ? 1 : 2 + Int((far - 74) / 20))
    }
}

/// Moves the row of covers to where the wheel is, gently, and says when it has arrived.
nonisolated struct Glide {
    private(set) var position: Double
    private var speed = 0.0
    var target: Double
    var isResting: Bool { position == target }

    init(at place: Double) { position = place; target = place }

    mutating func jump() { position = target; speed = 0 }

    mutating func move(_ seconds: Double) {
        // A fast spin would leave the covers far behind, so they skip most of the way.
        position = max(target - 8, min(target + 8, position))
        // A spring without overshoot.
        let stiffness = 15.0, gap = position - target, pull = (speed + stiffness * gap) * seconds, fade = exp(-stiffness * seconds)
        speed = (speed - stiffness * pull) * fade
        position = target + (gap + pull) * fade
        if abs(position - target) < 0.002, abs(speed) < 0.05 { jump() }
    }
}

/// The covers around the current album, with their reflections already drawn in. Only the nearest are kept, however large the library is.
@Observable final class FlowCovers {
    static let keeps = 60
    /// An album without a cover is remembered as nil.
    private(set) var pictures: [String: CGImage?] = [:]
    @ObservationIgnored private var loading: Set<String> = []
    /// Nearest first.
    @ObservationIgnored private var wanted: [String] = []

    func want(_ paths: [String]) {
        wanted = paths
        if pictures.count > Self.keeps {
            for path in pictures.keys.filter({ !paths.contains($0) }).prefix(pictures.count - Self.keeps / 2) { pictures.removeValue(forKey: path) }
        }
        loadNext()
    }

    /// Four at a time. While the wheel spins, what was wanted a moment ago is never started.
    private func loadNext() {
        while loading.count < 4, let path = wanted.first(where: { pictures[$0] == nil && !loading.contains($0) }) {
            loading.insert(path)
            Task {
                let picture = await Task.detached(priority: .userInitiated) { await AudioTags.smallCover(path: path, side: Self.pixels).flatMap(Self.reflected) }.value
                loading.remove(path)
                pictures.updateValue(picture, forKey: path)
                loadNext()
            }
        }
    }

    // MARK: Drawing

    /// The reflection's height, as a share of the cover's.
    nonisolated static let reflection = 0.3
    nonisolated private static let pixels = Int(CoverPlace.side) * 2

    /// The cover, cut to a square, above its fading mirror image.
    nonisolated static func reflected(_ cover: CGImage) -> CGImage? {
        let side = Double(pixels), floor = (side * reflection).rounded()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let page = CGContext(data: nil, width: pixels, height: pixels + Int(floor), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let fade = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0, alpha: 0.4), CGColor(gray: 0, alpha: 0)] as CFArray, locations: nil) else { return nil }
        page.interpolationQuality = .high
        let scale = side / Double(min(cover.width, cover.height)), size = CGSize(width: Double(cover.width) * scale, height: Double(cover.height) * scale)
        func draw() {
            page.saveGState()
            page.clip(to: CGRect(x: 0, y: 0, width: side, height: side))
            page.draw(cover, in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
            page.restoreGState()
        }
        page.saveGState()
        page.translateBy(x: 0, y: floor)
        page.scaleBy(x: 1, y: -1)
        draw()
        page.restoreGState()
        page.setBlendMode(.destinationIn)
        page.drawLinearGradient(fade, start: CGPoint(x: 0, y: floor), end: .zero, options: [])
        page.setBlendMode(.normal)
        page.translateBy(x: 0, y: floor)
        draw()
        return page.makeImage()
    }

    /// For albums without a cover, and for those whose cover isn't there yet.
    static let none = plain(note: true), pending = plain(note: false)
    private static func plain(note: Bool) -> CGImage? {
        let renderer = ImageRenderer(content: CoverView(image: nil, note: note ? 38 : 0).frame(width: CoverPlace.side, height: CoverPlace.side))
        renderer.scale = 2
        return renderer.cgImage.flatMap(reflected)
    }
}

/// The row of covers. Core Animation draws it from a handful of layers that are used again and again, so a thousand albums cost the same as ten.
/// It only works while something moves: at rest nothing runs.
struct CoverRow: NSViewRepresentable {
    let albums: [Album], selected: Int, covers: FlowCovers
    /// Handed over rather than read from `covers`, so that SwiftUI updates the row when one arrives.
    let pictures: [String: CGImage?]
    /// The card that turns around stands in for the middle cover.
    var hidesMiddle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeNSView(context: Context) -> Stage { Stage(covers: covers, at: selected, layout: context.environment.layout) }
    func updateNSView(_ view: Stage, context: Context) {
        view.hidesMiddle = hidesMiddle
        view.pictures = pictures
        view.show(albums, selected, jumps: reduceMotion)
    }
    static func dismantleNSView(_ view: Stage, coordinator: ()) { view.stop() }

    final class Stage: NSView {
        /// Fixed, because SwiftUI gives the view its size only after the first covers stand.
        private let size: CGSize, top: Double
        private let covers: FlowCovers
        private let stage = CALayer()
        private var layers: [Int: CALayer] = [:]
        private var albums: [Album] = []
        private(set) var glide: Glide
        private(set) var link: CADisplayLink?
        var hidesMiddle = false
        var pictures: [String: CGImage?] = [:]

        init(covers: FlowCovers, at place: Int, layout: ScreenLayout = .classic) {
            self.covers = covers
            (size, top) = (CGSize(width: layout.size.width, height: layout.height), CoverPlace.top(layout))
            glide = Glide(at: Double(place))
            super.init(frame: CGRect(origin: .zero, size: size))
            wantsLayer = true
            stage.frame = CGRect(origin: .zero, size: size)
            var perspective = CATransform3DIdentity
            perspective.m34 = -1 / CoverPlace.eye
            // The eye is level with the middle of the whole screen, half a title bar above the middle of this part.
            let up = TitleBar.height / 2
            stage.sublayerTransform = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(0, -up, 0), perspective), CATransform3DMakeTranslation(0, up, 0))
            layer?.addSublayer(stage)
        }
        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            stop()
            guard window != nil else { return }
            link = displayLink(target: self, selector: #selector(step))
            link?.isPaused = glide.isResting
            link?.add(to: .main, forMode: .common)
        }
        func stop() { link?.invalidate(); link = nil }

        func show(_ albums: [Album], _ selected: Int, jumps: Bool) {
            // The same array compares at once; a rescan brings a new one.
            if albums != self.albums { self.albums = albums; glide.target = Double(selected); glide.jump() }
            glide.target = Double(selected)
            if jumps { glide.jump() }
            let near = (0...6).flatMap { $0 == 0 ? [selected] : [selected + $0, selected - $0] }
            covers.want(near.compactMap { albums.indices.contains($0) ? albums[$0].songs.first?.path : nil })
            draw()
            link?.isPaused = glide.isResting
        }

        @objc private func step(_ link: CADisplayLink) {
            // After a rest, the time since the last frame says nothing.
            glide.move(min(1 / 30, max(1 / 240, link.targetTimestamp - link.timestamp)))
            draw()
            if glide.isResting { link.isPaused = true }
        }

        private func draw() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let shown = albums.indices.filter(near: glide.position)
            var spare = layers.filter { !shown.contains($0.key) }
            for i in shown {
                let cover: CALayer
                if let same = layers[i] { cover = same }
                else if let old = spare.popFirst() { cover = old.value; layers[old.key] = nil; layers[i] = cover }
                else { cover = add(); layers[i] = cover }
                let distance = Double(i) - glide.position, picture = albums[i].songs.first.flatMap { pictures[$0.path] }
                let contents = picture.map { $0 ?? FlowCovers.none } ?? FlowCovers.pending
                if cover.contents as! CGImage? !== contents { cover.contents = contents }
                cover.transform = CoverPlace(distance).transform
                cover.zPosition = -abs(distance) / 100  // nearer ones in front, without a visible change in size
                cover.isHidden = hidesMiddle && i == Int(glide.target)
            }
            for (i, cover) in spare { cover.removeFromSuperlayer(); layers[i] = nil }
        }

        private func add() -> CALayer {
            let cover = CALayer(), height = CoverPlace.side * (1 + FlowCovers.reflection)
            cover.bounds = CGRect(x: 0, y: 0, width: CoverPlace.side, height: height)
            cover.position = CGPoint(x: size.width / 2, y: size.height - top - height / 2)
            cover.minificationFilter = .trilinear
            cover.allowsEdgeAntialiasing = true
            stage.addSublayer(cover)
            return cover
        }
        /// How many layers there are. It stays small whatever the wheel does.
        var layerCount: Int { stage.sublayers?.count ?? 0 }
    }
}

nonisolated private extension Range<Int> {
    /// The albums close enough to the middle to be seen.
    func filter(near middle: Double) -> Range<Int> {
        clamped(to: Int((middle - CoverPlace.reach).rounded(.up))..<Int((middle + CoverPlace.reach).rounded(.down)) + 1)
    }
}

extension PlayerModel {
    /// The album that is turned around to its songs, and where its list is.
    var turnedAlbum: TurnedAlbum? {
        guard case .browse(.turned(let name)) = path.screen else { return nil }
        let songs = library.songs(on: name, by: nil)
        return TurnedAlbum(album: Album(name: name, songs: songs), selected: path.selected, first: path.top(of: songs.count))
    }

    /// Next and Previous flip through the covers too.
    func coverFlowTakes(_ button: WheelButton) -> Bool {
        guard path.screen == .browse(.coverFlow), button == .next || button == .previous else { return false }
        turn(button == .next ? 1 : -1)
        return true
    }
}

struct TurnedAlbum: Equatable {
    let album: Album, selected: Int, first: Int
}

struct CoverFlowView: View {
    let model: PlayerModel
    /// From 0, the cover, to 1, its songs.
    @State private var turn = 0.0
    @State private var isTurning = false
    /// Still drawn while the album turns back.
    @State private var last: TurnedAlbum?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let albums = model.library.lists.byArtist, place = min(model.path.row(of: .browse(.coverFlow)), albums.count - 1), turned = model.turnedAlbum
        ZStack(alignment: .top) {
            CoverRow(albums: albums, selected: place, covers: model.flowCovers, pictures: model.flowCovers.pictures, hidesMiddle: turned != nil || isTurning)
                .contentShape(.rect)
                .onTapGesture { spot in
                    let away = CoverPlace.album(at: spot.x - model.layout.size.width / 2)
                    if turned != nil { model.press(.menu) } else if away == 0 || model.isLocked { model.press(.select) } else { model.turn(away) }
                }
                .accessibilityHidden(true)
            VStack(spacing: 0) { model.label(albums[place].name); model.label(albums[place].artist) }
                .lineLimit(1).padding(.horizontal, 10).padding(.top, 118)
                .opacity(1 - turn)
                .accessibilityElement(children: .combine)
                .allowsHitTesting(false)
            if let shown = turned ?? last, turned != nil || isTurning {
                Card(model: model, shown: shown, cover: model.flowCovers.pictures[shown.album.songs.first?.path ?? ""] ?? nil, turn: turn)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onAppear { if turned != nil { turn = 1; last = turned } }
        .onChange(of: turned) { _, now in if let now { last = now } }
        .onChange(of: turned != nil) { _, opens in
            isTurning = !reduceMotion
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) { turn = opens ? 1 : 0 } completion: { isTurning = false }
        }
    }

    /// One side is the cover, the other the album's songs. It grows while it turns.
    private struct Card: View, Animatable {
        static let size = CGSize(width: 186, height: 149)  // reaches the bottom of the screen
        let model: PlayerModel, shown: TurnedAlbum, cover: CGImage?
        var turn: Double
        var animatableData: Double { get { turn } set { turn = newValue } }

        var body: some View {
            let grown = max(0, min(1, turn)), side = CoverPlace.side
            func between(_ from: Double, _ to: Double) -> Double { from + (to - from) * grown }
            let width = between(side, Self.size.width), height = between(side, Self.size.height)
            return Group {
                if turn < 0.5 {
                    Group {
                        // The picture has the reflection below the cover.
                        if let square = cover?.cropping(to: CGRect(x: 0, y: 0, width: cover!.width, height: cover!.width)) { Image(decorative: square, scale: 2).resizable() } else { CoverView(image: nil) }
                    }
                    .frame(width: side, height: side).scaleEffect(x: width / side, y: height / side)
                } else {
                    Songs(model: model, shown: shown).frame(width: Self.size.width, height: Self.size.height)
                        .scaleEffect(x: width / Self.size.width, y: height / Self.size.height)
                }
            }
            .frame(width: width, height: height)
            .rotation3DEffect(.degrees(turn < 0.5 ? turn * 180 : turn * 180 - 180), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .padding(.top, between(CoverPlace.top(model.layout), model.layout.size.height - 165))
        }
    }

    private struct Songs: View {
        private static let rowHeight = 19.0
        let model: PlayerModel, shown: TurnedAlbum

        var body: some View {
            let songs = shown.album.songs, fits = Browse.turned("").fits, scrolls = songs.count > fits
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    model.label(shown.album.name, 13)
                    model.label(shown.album.artist, 10.5, .regular).opacity(0.85)
                }
                .lineLimit(1).foregroundStyle(.white).padding(.horizontal, 7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(LinearGradient(colors: ScreenColor.albumHeader, startPoint: .top, endPoint: .bottom))
                VStack(spacing: 0) {
                    ForEach(shown.first..<min(shown.first + fits, songs.count), id: \.self) { i in
                        let on = i == shown.selected
                        HStack(spacing: 5) {
                            model.label(songs[i].title).lineLimit(1)
                            Spacer(minLength: 0)
                            model.label(clock(songs[i].duration), 11).fixedSize()
                        }
                        .padding(.leading, 7).padding(.trailing, scrolls ? 11 : 7)
                        .frame(height: Self.rowHeight)
                        .foregroundStyle(on ? .white : .black)
                        .background { if on { RowHighlight() } else if i % 2 == 1 { ScreenColor.songStripe } }
                        .contentShape(.rect)
                        .onTapGesture { model.click(i) }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                    }
                }
                .frame(height: Self.rowHeight * Double(fits), alignment: .top)
                .overlay(alignment: .topTrailing) {
                    if scrolls {
                        let track = Self.rowHeight * Double(fits), bar = max(14, track * Double(fits) / Double(songs.count))
                        ScreenColor.scrollTrack.frame(width: 6)
                            .overlay(alignment: .top) {
                                Capsule().fill(LinearGradient(colors: model.layout.highlight, startPoint: .top, endPoint: .bottom)).frame(width: 5, height: bar)
                                    .offset(y: (track - bar) * Double(shown.first) / Double(songs.count - fits))
                            }
                    }
                }
            }
            .background(ScreenColor.background)
            .border(ScreenColor.titleLine, width: 0.5)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
        }
    }
}
