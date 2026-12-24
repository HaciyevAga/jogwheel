import AppKit
import AVFoundation
import SwiftUI

nonisolated enum WheelButton: Sendable { case menu, previous, next, playPause, select }

/// Turns a finger's angle around the wheel into steps, 24 per full turn.
nonisolated struct WheelTracker: Sendable {
    static let step = Double.pi / 12
    private var last: Double
    private var leftover = 0.0
    private(set) var travelled = 0.0

    init(at angle: Double) { last = angle }

    /// Clockwise is positive.
    mutating func move(to angle: Double) -> Int {
        // Shortest way round, so crossing the 0/360 point doesn't jump a whole turn.
        let delta = (angle - last).remainder(dividingBy: 2 * .pi)
        last = angle
        travelled += abs(delta)
        leftover += delta
        let steps = (leftover / Self.step).rounded(.towardZero)
        leftover -= steps * Self.step
        return Int(steps)
    }
}

/// Turning slowly moves one row per step. Spinning fast covers more rows, up to a limit set by the list's length.
nonisolated struct WheelSpeed: Sendable {
    private var rate = 0.0  // steps per second, smoothed
    private var last = -Double.infinity
    private var direction = 0

    mutating func rows(for steps: Int, at time: Double, of count: Int) -> Int {
        let gap = time - last
        // After a pause or a change of direction, start again from single rows.
        if gap > 0.25 || steps.signum() != direction { rate = 0 }
        else { rate += (Double(abs(steps)) / max(gap, 0.001) - rate) * (1 - exp(-gap / 0.12)) }
        last = time
        direction = steps.signum()
        let limit = max(1, min(20, Double(count) / 20))
        return steps * Int(max(1, min(limit, (rate / 15) * (rate / 15))))
    }
}

/// The wheel's tick, made here rather than recorded.
/// An actor, because starting the Mac's audio can take a fifth of a second and must not hold up the wheel.
/// Not a system sound: those follow the alert volume, which many people keep near zero.
actor WheelClick {
    private var engine: AVAudioEngine?
    private var player = AVAudioPlayerNode()
    private var rest: Task<Void, Never>?
    private let tick: AVAudioPCMBuffer = {
        let rate = 44_100.0, length = 264  // 6 ms
        let buffer = AVAudioPCMBuffer(pcmFormat: AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, frameCapacity: AVAudioFrameCount(length))!
        buffer.frameLength = buffer.frameCapacity
        for i in 0..<length {
            let t = Double(i) / rate, turn = 2 * Double.pi * t
            let tones = 0.7 * sin(2300 * turn) + 0.3 * sin(5200 * turn), fade = exp(-t / 0.0011)
            buffer.floatChannelData![0][i] = Float(0.67 * tones * fade)
        }
        return buffer
    }()

    func play() {
        // It stops by itself when headphones are plugged in or out. A new one picks up the new output.
        if engine?.isRunning != true {
            let fresh = AVAudioEngine()
            player = AVAudioPlayerNode()
            fresh.attach(player)
            fresh.connect(player, to: fresh.mainMixerNode, format: tick.format)
            guard (try? fresh.start()) != nil else { return }
            player.play()
            engine = fresh
        }
        player.scheduleBuffer(tick, at: nil, options: .interrupts, completionHandler: nil)
        rest?.cancel()
        rest = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { sleep() } }
    }

    /// A running engine keeps the Mac's audio awake.
    private func sleep() { engine?.stop(); engine = nil }
}

nonisolated enum WheelGeometry {
    static let hub = 0.37  // the classic's centre button radius, as a share of the wheel radius

    /// Clockwise angle from the top. `y` points down.
    static func angle(x: Double, y: Double) -> Double { atan2(x, -y) }

    static func button(x: Double, y: Double, radius: Double, hub: Double = hub) -> WheelButton? {
        let distance = (x * x + y * y).squareRoot() / radius
        if distance <= hub { return .select }
        guard distance <= 1 else { return nil }
        return abs(x) > abs(y) ? (x > 0 ? .next : .previous) : (y > 0 ? .playPause : .menu)
    }
}

/// Mouse and trackpad input for the wheel. Drawing happens in SwiftUI underneath.
struct WheelInput: NSViewRepresentable {
    var hub = WheelGeometry.hub
    /// The player lies on its side, a quarter turned to the left, so Menu is on the left.
    var lies = false
    var onTurn: (Int) -> Void
    var onPress: (WheelButton) -> Void
    /// The button under the pointer while it is down, or nil once it is let go or starts turning.
    var onHold: (WheelButton?) -> Void
    /// A button kept down for a while, then again and again until it is let go. Says whether that did anything; if not, it stays an ordinary press.
    var onLongPress: (WheelButton) -> Bool

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) { view.hub = hub; view.lies = lies; view.onTurn = onTurn; view.onPress = onPress; view.onHold = onHold; view.onLongPress = onLongPress }

    final class InputView: NSView {
        var hub = WheelGeometry.hub
        var lies = false
        var onTurn: (Int) -> Void = { _ in }
        var onPress: (WheelButton) -> Void = { _ in }
        var onHold: (WheelButton?) -> Void = { _ in }
        var onLongPress: (WheelButton) -> Bool = { _ in false }
        private var longPress: Task<Void, Never>?
        private var tracker: WheelTracker?
        private var pressed: WheelButton?
        private var scrolled = 0.0

        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? {
            let p = convert(point, from: superview)
            return hypot(p.x - bounds.midX, p.y - bounds.midY) <= bounds.width / 2 ? self : nil
        }

        private func offset(_ event: NSEvent) -> (x: Double, y: Double) {
            let p = convert(event.locationInWindow, from: nil)
            let (x, y) = (p.x - bounds.midX, p.y - bounds.midY)
            return lies ? (-y, x) : (x, y)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeKey()
            let p = offset(event)
            pressed = WheelGeometry.button(x: p.x, y: p.y, radius: bounds.width / 2, hub: hub)
            onHold(pressed)
            tracker = pressed == .select ? nil : WheelTracker(at: WheelGeometry.angle(x: p.x, y: p.y))
            longPress?.cancel()
            guard let button = pressed else { return }
            longPress = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(600))
                while !Task.isCancelled, let self, onLongPress(button) {
                    pressed = nil  // letting go is no longer a press
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
        override func mouseDragged(with event: NSEvent) {
            let p = offset(event)
            // Close to the centre, a tiny move is a huge angle.
            guard hypot(p.x, p.y) > bounds.width / 2 * hub * 0.5 else { return }
            if let steps = tracker?.move(to: WheelGeometry.angle(x: p.x, y: p.y)), steps != 0 { longPress?.cancel(); onHold(nil); turn(steps) }
        }
        override func mouseUp(with event: NSEvent) {
            let p = offset(event)
            let released = WheelGeometry.button(x: p.x, y: p.y, radius: bounds.width / 2, hub: hub)
            if let pressed, pressed == released, (tracker?.travelled ?? 0) < WheelTracker.step { onPress(pressed) }
            tracker = nil
            pressed = nil
            longPress?.cancel()
            onHold(nil)
        }
        override func scrollWheel(with event: NSEvent) {
            guard event.momentumPhase.isEmpty else { return }  // coasting would overshoot the row you want
            if event.phase == .began { scrolled = 0 }
            scrolled -= event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 14 : 1)
            let steps = scrolled.rounded(.towardZero)
            scrolled -= steps
            if steps != 0 { turn(Int(steps)) }
        }
        private func turn(_ steps: Int) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            onTurn(steps)
        }
    }
}
