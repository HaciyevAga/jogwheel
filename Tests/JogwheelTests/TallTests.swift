import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

@Suite struct TallTests {
    @Test func theCentreButtonIsLarger() {
        let wheel = WheelInput.InputView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
        wheel.hub = 0.484
        var pressed: [WheelButton] = []
        wheel.onPress = { button in pressed.append(button) }
        let window = NSWindow(contentRect: wheel.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = wheel
        func click(_ x: Double, _ y: Double) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
                if type == .leftMouseDown { wheel.mouseDown(with: event) } else { wheel.mouseUp(with: event) }
            }
        }
        // Top, right, bottom, left, and inside the larger centre button.
        for (x, y) in [(75, 140), (140, 75), (75, 10), (10, 75), (105, 75)] as [(Double, Double)] { click(x, y) }
        #expect(pressed == [.menu, .next, .playPause, .previous, .select])
    }
}
