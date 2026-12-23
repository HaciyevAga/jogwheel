import AVFoundation
import SwiftUI

/// What the wheel changes during a video or slideshow. Shown at the bottom of the picture until the wheel rests.
nonisolated enum MediaBar: Sendable { case volume, position, brightness }

/// Plays a video on the player's screen.
@Observable final class VideoPlayback {
    @ObservationIgnored let player = AVPlayer()
    private(set) var file: FoundFile?
    private(set) var isPlaying = false
    private(set) var duration = 0.0
    /// On fills the screen and cuts off the sides. Off leaves black bars.
    var fitsToScreen = UserDefaults.standard.bool(forKey: "fitToScreen") {
        didSet { UserDefaults.standard.set(fitsToScreen, forKey: "fitToScreen") }
    }
    @ObservationIgnored var onEnd: () -> Void = {}
    @ObservationIgnored var onProblem: () -> Void = {}
    /// The videos beside this one, for Next and Previous.
    @ObservationIgnored private var others: [FoundFile] = []
    /// Where the wheel has moved to, until the picture has caught up.
    @ObservationIgnored private var target: Double?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var end: (any NSObjectProtocol)?

    var position: Double { max(0, target ?? player.currentTime().seconds) }

    func play(_ file: FoundFile, among others: [FoundFile], volume: Int) {
        stop()
        self.file = file
        self.others = others
        setVolume(volume)
        let item = AVPlayerItem(url: file.url)
        end = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onEnd() }
        }
        player.replaceCurrentItem(with: item)
        player.play()
        isPlaying = true
        loading = Task {
            let facts = try? await item.asset.load(.isPlayable, .duration)
            if Task.isCancelled { return }
            guard let facts, facts.0 else { return onProblem() }
            duration = facts.1.seconds.isFinite ? facts.1.seconds : 0
        }
    }

    func stop() {
        loading?.cancel()
        end.map(NotificationCenter.default.removeObserver)
        end = nil
        player.replaceCurrentItem(with: nil)
        (file, isPlaying, duration, target) = (nil, false, 0, nil)
    }

    func pause() { if isPlaying { playPause() } }
    func playPause() {
        guard file != nil else { return }
        isPlaying.toggle()
        if isPlaying { player.play() } else { player.pause() }
    }

    func setVolume(_ volume: Int) { player.volume = Float(volume) / 100 }

    /// Previous starts the video over, or goes back to the one before if it has only just begun.
    func skip(_ by: Int, volume: Int) {
        guard let file, let i = others.firstIndex(of: file) else { return }
        if by < 0, position > 3 || i == 0 { return seek(to: 0) }
        if others.indices.contains(i + by) { play(others[i + by], among: others, volume: volume) }
    }

    /// One step of the wheel is five seconds, or more in a long film. Says whether anything moved.
    func scrub(_ steps: Int) -> Bool {
        guard duration > 0 else { return false }
        let before = position, wanted = max(0, min(duration - 1, before + Double(steps) * max(5, duration / 240)))
        guard abs(wanted - before) > 0.1 else { return false }
        seek(to: wanted)
        return true
    }

    private func seek(to seconds: Double) {
        target = seconds
        let near = CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: near, toleranceAfter: near) { [weak self] arrived in
            // Turning on cancels this jump and starts the next.
            Task { @MainActor in if arrived, self?.target == seconds { self?.target = nil } }
        }
    }
}

struct VideoView: View {
    let model: PlayerModel

    var body: some View {
        Picture(player: model.media.video.player, fills: model.media.video.fitsToScreen)
            .background(.black)
            .overlay(alignment: .bottom) { MediaBarView(model: model) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(model.media.video.file?.name ?? "")
    }

    private struct Picture: NSViewRepresentable {
        let player: AVPlayer, fills: Bool

        func makeNSView(context: Context) -> NSView {
            let view = NSView(), layer = AVPlayerLayer(player: player)
            layer.backgroundColor = .black
            view.layer = layer
            view.wantsLayer = true
            return view
        }
        func updateNSView(_ view: NSView, context: Context) { (view.layer as? AVPlayerLayer)?.videoGravity = fills ? .resizeAspectFill : .resizeAspect }
        static func dismantleNSView(_ view: NSView, coordinator: ()) { (view.layer as? AVPlayerLayer)?.player = nil }
    }
}

/// What the wheel is changing. A paused video shows how far it is.
struct MediaBarView: View {
    let model: PlayerModel

    var body: some View {
        let isPaused = model.path.screen == .media(.video) && !model.media.video.isPlaying
        if let bar = model.media.bar ?? (isPaused ? .position : nil) {
            Group {
                switch bar {
                case .volume:
                    let volume = model.mediaVolume ?? 0, limit = model.mediaVolumeLimit
                    HStack(spacing: 6) {
                        Image(systemName: "speaker.fill")
                        GlassBar(share: Double(volume) / 100, limit: Double(limit) / 100)
                        Image(systemName: "speaker.wave.3.fill")
                    }
                    .font(.system(size: 10))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Volume").accessibilityValue(limit < 100 ? "\(volume) percent, limited to \(limit)" : "\(volume) percent")
                case .brightness: BrightnessBar(brightness: model.backlight.brightness)
                case .position: position
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8).frame(height: 24)
            .background(.black.opacity(0.65))
        }
    }

    private var position: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let video = model.media.video
            HStack(spacing: 6) {
                if !video.isPlaying { Image(systemName: "pause.fill").font(.system(size: 9)) }
                model.label(clock(video.position), 10.5)
                GlassBar(share: video.duration > 0 ? video.position / video.duration : 0, marker: model.media.bar == .position)
                model.label("-" + clock(video.duration - video.position), 10.5)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Position").accessibilityValue("\(clock(video.position)) of \(clock(video.duration))")
        }
    }
}
