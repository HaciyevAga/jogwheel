import Observation
import SwiftUI

/// Random covers from the user's library, for the half of the screen beside the main menu. Every album comes once before any comes again.
@Observable final class Slideshow {
    private(set) var picture: CGImage?
    /// None of the albums it tried has a cover.
    private(set) var isEmpty = true
    /// Three beside each other, for the Tall's preview panel.
    private(set) var row: [CGImage] = []
    @ObservationIgnored private var oldest = 0
    @ObservationIgnored private var albums: [Album] = []
    @ObservationIgnored private var waiting: [Album] = []

    func use(_ albums: [Album]) {
        // The same array compares at once; a rescan brings a new one.
        guard albums != self.albums else { return }
        self.albums = albums
        waiting = []
        row = []
        isEmpty = albums.isEmpty
        if isEmpty { picture = nil }
    }

    /// Moves on to another cover.
    func next() async {
        // After this many albums without a cover, the rest of the library probably has none either.
        for _ in 0..<min(albums.count, 30) {
            if waiting.isEmpty { waiting = albums.shuffled() }
            guard let song = waiting.removeLast().songs.first else { continue }
            let found = await Task.detached(priority: .utility) { await AudioTags.smallCover(path: song.path, side: Int(ScreenLayout.classic.size.height) * 2) }.value
            guard !Task.isCancelled else { return }
            if let found { picture = found; return }
        }
        isEmpty = picture == nil
    }

    /// Fills the row, then changes one cover at a time.
    func nextInRow() async {
        await next()
        guard !Task.isCancelled, let picture else { return }
        if row.count < 3 { row.append(picture) } else { row[oldest] = picture; oldest = (oldest + 1) % 3 }
    }
}

/// The cover beside the main menu and the Music menu: the slideshow, or the current song's cover for someone without covers of their own.
struct MenuCover: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if !model.slideshow.isEmpty { Drift(slideshow: model.slideshow, still: reduceMotion).background { CoverView(image: nil) } }
            else if let cover = model.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) { Drift(picture: cover, still: reduceMotion).id(model.artwork) }
            else { CoverView(image: nil) }
        }
        .frame(width: ScreenLayout.classic.size.width / 2, height: ScreenLayout.classic.size.height).clipped()
        .onChange(of: model.library.albums, initial: true) { _, albums in model.slideshow.use(albums) }
    }
}

/// A cover is wider than its half of the screen, so it drifts slowly across. Then the next one fades in, if there is a slideshow.
/// Core Animation moves the picture, so the app does no work per frame. SwiftUI's own animation took a whole processor core.
private struct Drift: NSViewRepresentable {
    var picture: CGImage?
    var slideshow: Slideshow?
    let still: Bool

    func makeNSView(context: Context) -> Slides { Slides(picture, slideshow, still: still) }
    func updateNSView(_ view: Slides, context: Context) {}

    final class Slides: NSView {
        /// Seconds from one cover to the next.
        private static let pause = 12.0, fade = 1.2
        private let first: CGImage?, slideshow: Slideshow?, still: Bool
        private var turns: Task<Void, Never>?
        private var toTheLeft = Bool.random()

        init(_ picture: CGImage?, _ slideshow: Slideshow?, still: Bool) {
            (first, self.slideshow, self.still) = (picture ?? slideshow?.picture, slideshow, still)
            super.init(frame: .zero)
            wantsLayer = true
        }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            turns?.cancel()
            guard window != nil else { return }
            if let first { show(first, fades: false) }
            guard let slideshow else { return }
            turns = Task { [weak self] in
                // Coming back to the menu goes on with the cover that was there.
                if self?.first != nil { try? await Task.sleep(for: .seconds(Self.pause)) }
                while !Task.isCancelled {
                    // Behind other windows, or with the player hidden, there is no one to show it to.
                    if self?.window?.occlusionState.contains(.visible) == true || slideshow.picture == nil {
                        await slideshow.next()
                        if !Task.isCancelled, let picture = slideshow.picture { self?.show(picture, fades: true) }
                    }
                    try? await Task.sleep(for: .seconds(Self.pause))
                }
            }
        }

        private func show(_ picture: CGImage, fades: Bool) {
            guard let layer else { return }
            let slide = CALayer(), screen = ScreenLayout.classic.size, side = screen.height, half = side / 2, ends = [half, screen.width / 2 - half]
            slide.contents = picture
            slide.contentsGravity = .resizeAspectFill
            slide.minificationFilter = .trilinear
            slide.masksToBounds = true
            slide.frame = CGRect(x: 0, y: 0, width: side, height: side)
            slide.position.x = toTheLeft ? ends[1] : ends[0]
            if !still {
                let drift = CABasicAnimation(keyPath: "position.x")
                drift.fromValue = toTheLeft ? ends[0] : ends[1]
                drift.duration = Self.pause + Self.fade + 3
                drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // Slow enough that more frames would only cost battery.
                drift.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: 30, preferred: 30)
                slide.add(drift, forKey: "drift")
            }
            toTheLeft.toggle()
            let old = layer.sublayers ?? []
            layer.addSublayer(slide)
            if fades {
                CATransaction.begin()
                CATransaction.setCompletionBlock { old.forEach { $0.removeFromSuperlayer() } }
                let fade = CABasicAnimation(keyPath: "opacity")
                fade.fromValue = 0
                fade.duration = Self.fade
                slide.add(fade, forKey: "fade")
                CATransaction.commit()
            } else { old.forEach { $0.removeFromSuperlayer() } }
        }
    }
}
