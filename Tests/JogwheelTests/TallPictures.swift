import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI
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

extension ExtraPictures {
    /// Video Camera, without a camera.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PLAYER"] == "tall")) func videoCamera() async throws {
        let box = try Box(), camera = model.media.camera
        try await box.film("clip.mp4", seconds: 3)
        let film = camera.pretend(in: box.url.appending(path: "Camera Roll"), clip: box.url.appending(path: "clip.mp4"))
        // Something to look at, as wide as what a Mac's camera sees.
        let view = ImageRenderer(content: LinearGradient(colors: [.cyan, .white, .orange], startPoint: .top, endPoint: .bottom).overlay { Image(systemName: "sailboat.fill").font(.system(size: 90)).foregroundStyle(.indigo) }.frame(width: 384, height: 216))
        (film.picture.contents, film.picture.contentsGravity, film.picture.backgroundColor) = (view.cgImage, .resizeAspect, .black)

        camera.ask = { try? await Task.sleep(for: .seconds(1)); return (false, false) }
        try model.choose("Video Camera")
        try await shot("camera-asks")
        try await wait { camera.isAllowed != nil }
        try await shot("camera-declined")
        _ = model.hold(.menu)
        camera.ask = { (true, true) }
        try model.choose("Video Camera")
        try await wait { model.path.screen == .media(.camera) }
        try await shot("camera")
        for _ in 0..<3 { model.press(.select); model.press(.select) }
        model.press(.select); film.currentTime = 83
        try await shot("camera-recording")
        model.press(.menu)
        try await wait { camera.clips.allSatisfy { $0.length > 0 } }
        model.turn(1)
        try await shot("camera-roll")
        #expect(model.hold(.select))
        try await shot("camera-roll-delete")
        model.turn(1); model.press(.select)
        try await shot("camera-roll-delete-all")
        model.press(.menu); _ = model.hold(.menu)
        try model.choose("Videos")
        try await shot("camera-in-videos")
        _ = model.hold(.menu)
    }
}
