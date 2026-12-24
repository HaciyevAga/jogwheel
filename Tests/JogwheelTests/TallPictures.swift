import AppKit
@preconcurrency import ScreenCaptureKit
import Testing
@testable import Jogwheel

nonisolated private let pictures = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }

/// The Tall halfway between standing and lying. Off by default, like the others in ManualChecks.swift: set SNAPSHOT_DIR.
@Suite(.enabled(if: pictures != nil)) struct TallPictures {
    @Test func turning() async throws {
        let before = UserDefaults.standard.object(forKey: "player")
        defer { UserDefaults.standard.set(before, forKey: "player") }
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.player = .tall
        model.library.show((0..<4).map { Track(path: "/\($0).mp3", modified: 0, title: "Song", artist: "Mara Quill", album: "Album \($0)", number: 1, duration: 100) })
        let panel = DevicePanel(model: model)
        panel.reducesMotion = { false }
        panel.center(); panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200))
        // Slow enough to take pictures of it.
        panel.contentView!.layer!.speed = 0.1
        for (name, step) in [("down", { model.open(.browse(.coverFlow)) }), ("up", { model.press(.menu) })] as [(String, () -> Void)] {
            step()
            for i in 0..<5 {
                let shown = try await SCShareableContent.currentProcess.windows.first { $0.windowID == CGWindowID(panel.windowNumber) }
                let settings = SCStreamConfiguration()
                (settings.width, settings.height, settings.showsCursor) = (Int(panel.frame.width), Int(panel.frame.height), false)
                settings.ignoreShadowsSingleWindow = true
                let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: try #require(shown)), configuration: settings)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: pictures!.appending(path: "turning-\(name)-\(i).png"))
                try await Task.sleep(for: .milliseconds(850))
            }
            try await Task.sleep(for: .milliseconds(1500))
        }
        #expect(panel.frame.size == Player.tall.size)
    }
}
