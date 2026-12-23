import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI
import Testing
@testable import Jogwheel

nonisolated private let pictures = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }

/// Pictures of every screen of the Extras menu, with made-up data. Off by default, like the others in ManualChecks.swift: set SNAPSHOT_DIR.
@Suite(.serialized, .enabled(if: pictures != nil)) struct ExtraPictures {
    let model: PlayerModel = {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.typeface = ProcessInfo.processInfo.environment["FONT"].flatMap(Typeface.init) ?? .chicago
        model.power.battery = Battery([["Type": "InternalBattery", "Current Capacity": 80, "Max Capacity": 100, "Power Source State": "Battery Power"]])
        return model
    }()

    /// The real window. An app may photograph its own without permission.
    func shot(_ name: String) async throws {
        let window = DevicePanel(model: model)
        if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) { window.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY - 230)) }
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200))
        let shown = try await SCShareableContent.currentProcess.windows.first { $0.windowID == CGWindowID(window.windowNumber) }
        let settings = SCStreamConfiguration()
        (settings.width, settings.height) = (Int(window.frame.width) * 2, Int(window.frame.height) * 2)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        settings.colorSpaceName = CGColorSpace.sRGB
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: try #require(shown)), configuration: settings)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: pictures!.appending(path: "extras-\(name).png"))
    }
    func screen(_ extra: Extra, row: Int = 0, _ name: String) async throws {
        model.open(.extra(extra)); model.move(to: row)
        try await shot(name)
        _ = model.hold(.menu)
    }

    @Test func clocks() async throws {
        let clocks = model.extras.clocks, before = (clocks.zones, clocks.hour24, clocks.inTitle)
        defer { (clocks.zones, clocks.hour24, clocks.inTitle) = before }
        try await screen(.menu, "menu")
        (clocks.zones, clocks.hour24) = (["America/New_York", "Asia/Tokyo", "Europe/London", "America/Argentina/Buenos_Aires", "Australia/Sydney"], false)
        try await screen(.clocks, row: 1, "clocks")
        try await screen(.clocks, row: 5, "clocks-end")
        try await screen(.clock("Asia/Tokyo"), row: 1, "clocks-one")
        try await screen(.regions, "clocks-regions")
        try await screen(.cities("Asia"), row: 12, "clocks-cities")
        clocks.inTitle = true
        try await screen(.dateAndTime, row: 1, "date-and-time")
        try await shot("time-in-title")
        clocks.hour24 = true
        try await screen(.clocks, row: 2, "clocks-24-hours")
    }
}
