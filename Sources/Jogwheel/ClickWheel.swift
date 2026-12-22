import AppKit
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

nonisolated enum WheelGeometry {
    static let hub = 0.37  // centre button radius, as a share of the wheel radius

    /// Clockwise angle from the top. `y` points down.
    static func angle(x: Double, y: Double) -> Double { atan2(x, -y) }

    static func button(x: Double, y: Double, radius: Double) -> WheelButton? {
        let distance = (x * x + y * y).squareRoot() / radius
        if distance <= hub { return .select }
        guard distance <= 1 else { return nil }
        return abs(x) > abs(y) ? (x > 0 ? .next : .previous) : (y > 0 ? .playPause : .menu)
    }
}

/// Mouse and trackpad input for the wheel. Drawing happens in SwiftUI underneath.
struct WheelInput: NSViewRepresentable {
    var onTurn: (Int) -> Void
    var onPress: (WheelButton) -> Void
    /// The button under the pointer while it is down, or nil once it is let go or starts turning.
    var onHold: (WheelButton?) -> Void

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) { view.onTurn = onTurn; view.onPress = onPress; view.onHold = onHold }

    final class InputView: NSView {
        var onTurn: (Int) -> Void = { _ in }
        var onPress: (WheelButton) -> Void = { _ in }
        var onHold: (WheelButton?) -> Void = { _ in }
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
            return (p.x - bounds.midX, p.y - bounds.midY)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeKey()
            let p = offset(event)
            pressed = WheelGeometry.button(x: p.x, y: p.y, radius: bounds.width / 2)
            onHold(pressed)
            tracker = pressed == .select ? nil : WheelTracker(at: WheelGeometry.angle(x: p.x, y: p.y))
        }
        override func mouseDragged(with event: NSEvent) {
            let p = offset(event)
            // Close to the centre, a tiny move is a huge angle.
            guard hypot(p.x, p.y) > bounds.width / 2 * WheelGeometry.hub * 0.5 else { return }
            if let steps = tracker?.move(to: WheelGeometry.angle(x: p.x, y: p.y)), steps != 0 { onHold(nil); turn(steps) }
        }
        override func mouseUp(with event: NSEvent) {
            let p = offset(event)
            let released = WheelGeometry.button(x: p.x, y: p.y, radius: bounds.width / 2)
            if let pressed, pressed == released, (tracker?.travelled ?? 0) < WheelTracker.step { onPress(pressed) }
            tracker = nil
            pressed = nil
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
