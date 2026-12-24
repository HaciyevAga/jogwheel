import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

@Suite(.serialized) struct TallTests {
    /// Starts as the Tall with the preview panel, and puts the saved settings back.
    private func tall(_ test: (PlayerModel) async throws -> Void) async rethrows {
        let keys = ["player", "bodyColor", "previewPanel", "mainMenu", "mainMenuOffered"], before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject)
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.player = .tall
        try await test(model)
    }
    private let songs = (0..<40).map { Track(path: "/\($0).mp3", modified: 0, title: "Song \($0)", artist: "Mara Quill", album: "Album \($0 / 4)", number: $0 % 4, duration: 100) }

    @Test func screensFillTheTallScreen() {
        let panel = ScreenLayout.tall(panel: true), plain = ScreenLayout.tall(panel: false)
        #expect(panel.fits(.main) == 9 && plain.fits(.main) == 11 && panel.fits(.songs) == 11 && panel.fits(.albums) == 6)
        #expect(abs(panel.rowHeight(on: .main) * 9 + ScreenLayout.panel - panel.height) < 1e-9 && abs(plain.rowHeight(on: .main) * 11 - plain.height) < 1e-9)
        #expect(panel.fits(.media(.album(nil))) % panel.columns(.media(.album(nil))) == 0)
        // On its side it shows what the classic shows.
        for screen in [Screen.main, .songs, .albums, .media(.album(nil)), .extra(.clocks), .extra(.quiz)] {
            #expect(ScreenLayout.side.fits(screen) == screen.fits && ScreenLayout.classic.fits(screen) == screen.fits && ScreenLayout.side.columns(screen) == screen.columns)
        }
        #expect(ScreenLayout.side.size == CGSize(width: panel.size.height, height: panel.size.width))
    }

    @Test func theSelectionStaysVisibleWhenRowsChange() {
        var path = MenuPath()
        path.upright = .tall(panel: false)
        path.open(.songs); path.move(by: 10, of: 40); #expect(path.top(of: 40) == 0)
        path.move(by: 1, of: 40); #expect(path.top(of: 40) == 1)
        path.move(by: -11, of: 40); path.move(by: 10, of: 40)
        path.upright = .classic
        #expect(path.top(of: 40) == 3)  // the eleventh row is the last of eight
        // Thumbnails keep whole lines, five on the classic and four here.
        path.open(.media(.album(nil))); path.move(by: 24, of: 103); #expect(path.top(of: 103) == 5)
        path.upright = .tall(panel: true); #expect(path.top(of: 103) % 4 == 0)
    }

    @Test func settingsAreGroupedButComplete() async throws {
        try await tall { model in
            @MainActor func titles(_ rows: [Row]) -> [String] { rows.map { $0.title } }
            let grouped = titles(model.settingsRows()).filter { SettingsGroup(rawValue: $0.lowercased()) == nil } + SettingsGroup.allCases.flatMap { titles(model.settingsRows($0)) }
            model.player = .classic
            #expect(grouped.sorted() == titles(model.settingsRows()).sorted())
            model.player = .tall
            model.open(.settings); try model.choose("General"); #expect(model.path.screen == .settingsGroup(.general))
            let clicks = model.clicks
            defer { model.clicks = clicks }
            try model.choose("Clicker"); #expect(model.clicks != clicks && model.path.screen == .settingsGroup(.general))
            try model.choose("Main Menu"); try model.choose("Preview Panel")
            #expect(!model.previewPanel && model.path.upright == .tall(panel: false) && !PlayerModel().previewPanel)
            model.player = .classic
            #expect(!model.rows.contains { $0.title == "Preview Panel" })
        }
    }

    @Test func itLiesDownForWideScreensOnly() async throws {
        await tall { model in
            model.library.show(songs)
            var turns = 0
            model.onTurn = { turns += 1 }
            #expect(model.layout == .tall(panel: true) && model.windowSize == Player.tall.size)
            model.open(.music); model.open(.browse(.coverFlow))
            #expect(turns == 1 && model.layout == .side && model.windowSize == CGSize(width: Player.tall.size.height, height: Player.tall.size.width))
            model.press(.select); #expect(turns == 1 && model.layout == .side)  // the turned cover
            model.press(.menu); model.press(.menu); #expect(turns == 2 && model.layout.isTall && model.path.screen == .music)
            model.open(.browse(.coverFlow)); _ = model.hold(.menu); #expect(turns == 4 && model.layout.isTall)
            model.open(.extra(.rebound)); #expect(turns == 4 && model.layout.isTall)
            model.open(.extra(.solitaire)); #expect(turns == 5 && model.layout == .side)
            _ = model.hold(.menu); #expect(turns == 6)
            model.player = .classic
            model.open(.browse(.coverFlow)); #expect(turns == 6 && model.layout == .classic)
        }
    }

    @Test func theWheelTurnsWithThePlayer() {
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
        (pressed, wheel.lies) = ([], true)
        for (x, y) in [(10, 75), (75, 140), (140, 75), (75, 10), (75, 105)] as [(Double, Double)] { click(x, y) }
        #expect(pressed == [.menu, .next, .playPause, .previous, .select])
    }

    @Test(arguments: [true, false]) func theWindowTurnsAndComesBack(reducesMotion: Bool) async throws {
        try await tall { model in
            model.library.show(songs)
            let panel = DevicePanel(model: model), display = try #require(NSScreen.main).visibleFrame
            defer { panel.orderOut(nil) }
            panel.reducesMotion = { reducesMotion }
            // Near the left edge there is only room to stand, so it has to move over.
            for x in [display.midX.rounded(), display.minX] {
                panel.setFrame(CGRect(origin: CGPoint(x: x, y: (display.midY - 200).rounded()), size: Player.tall.size), display: true)
                panel.orderFrontRegardless()
                let stood = panel.frame
                model.open(.browse(.coverFlow))
                #expect(reducesMotion == (panel.frame.size == model.windowSize) && panel.hasShadow == reducesMotion)
                try await Task.sleep(for: .milliseconds(150))
                if !reducesMotion { #expect(panel.frame.width == panel.frame.height && panel.frame.width > 510, "room for every angle") }
                try await Task.sleep(for: .milliseconds(reducesMotion ? 0 : 550))
                #expect(panel.frame.size == model.windowSize && model.layout == .side && display.contains(panel.frame) && panel.hasShadow)
                if x > display.minX { #expect(abs(panel.frame.midX - stood.midX) <= 1 && abs(panel.frame.midY - stood.midY) <= 1) }
                model.press(.menu)
                // Changing one's mind halfway is fine too.
                if !reducesMotion { try await Task.sleep(for: .milliseconds(150)); model.open(.browse(.coverFlow)); try await Task.sleep(for: .milliseconds(150)); model.press(.menu) }
                try await Task.sleep(for: .milliseconds(reducesMotion ? 100 : 700))
                #expect(panel.frame == stood && panel.hasShadow, "\(panel.frame), not \(stood)")
            }
        }
    }
}

/// Writes a short video wherever it is told to record.
final class FakeFilm: Filming {
    let picture = CALayer(), clip: URL
    var currentTime = 0.0, isOn = false, works = true, file: URL?
    var onEnd: (Bool) -> Void = { _ in }
    init(_ clip: URL) { self.clip = clip; picture.backgroundColor = NSColor.systemTeal.cgColor }
    func open() { isOn = true; if !works { onEnd(false) } }
    func close() { isOn = false }
    func record(to file: URL) { self.file = file }
    func stop() { end() }
    func end(isSaved: Bool = true) {
        guard let file else { return }
        self.file = nil
        // The clock is too coarse for the names.
        if isSaved { try! FileManager.default.copyItem(at: clip, to: file.deletingLastPathComponent().appending(path: "\(UUID()).mov")) }
        onEnd(isSaved)
    }
}

extension VideoCamera {
    /// Films into a folder of its own, and never asks macOS.
    func pretend(in folder: URL, clip: URL) -> FakeFilm {
        let film = FakeFilm(clip)
        (self.folder, self.film) = (folder, film)
        (ask, hasCamera, trash) = ({ (true, true) }, { true }, { try FileManager.default.removeItem(at: $0) })
        return film
    }
}

@Suite(.serialized) struct VideoCameraTests {
    /// The Tall with a camera that isn't one.
    private func camera(_ test: (PlayerModel, VideoCamera, FakeFilm) async throws -> Void) async throws {
        let keys = ["player", "mainMenu", "mainMenuOffered"], before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject)
        let box = try Box(), model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.player = .tall
        try await box.film("clip.mp4", seconds: 1)
        try await test(model, model.media.camera, model.media.camera.pretend(in: box.url.appending(path: "Camera Roll"), clip: box.url.appending(path: "clip.mp4")))
    }
    private func open(_ model: PlayerModel) async throws {
        _ = model.hold(.menu)
        try model.choose("Video Camera")
        try await wait { model.path.screen == .media(.camera) }
    }

    @Test func recordPlayAndDelete() async throws {
        try await camera { model, camera, film in
            #expect(model.titles.contains("Video Camera") && !film.isOn && camera.isAllowed == nil)
            try await open(model)
            #expect(film.isOn && model.layout == .side)
            for _ in 0..<2 {
                model.press(.select); #expect(camera.state == .recording && film.file != nil)
                model.press(.select); #expect(camera.state == .idle && film.isOn)
            }
            // Leaving saves the recording, and switches the camera off.
            model.press(.select); model.press(.menu)
            #expect(model.path.screen == .media(.cameraRoll) && model.layout.isTall && !film.isOn && camera.clips.count == 3)
            try await wait { camera.clips.allSatisfy { $0.length > 0.5 } }
            #expect(model.rows.first?.detail == "0:01")
            model.press(.select)
            #expect(model.path.screen == .media(.video) && model.media.video.file?.path == camera.clips[0].file.path && !film.isOn)
            model.press(.menu)

            let second = camera.clips[1].file
            model.turn(1); #expect(model.hold(.select) && model.popup?.rows.map { $0.title } == ["Delete", "Delete All", "Show in Finder", "Cancel"])
            model.press(.select)
            #expect(camera.clips.count == 2 && !camera.clips.contains { $0.file == second } && model.path.selected == 1)
            // The videos are in Videos too, but opening that doesn't ask for the camera.
            _ = model.hold(.menu)
            try model.choose("Videos"); try model.choose("Camera Videos")
            #expect(model.path.screen == .media(.cameraRoll) && model.rows.count == 2 && !film.isOn)
            // Play finds the right video below that row, even beside a folder of the same name.
            model.press(.menu)
            let sea = FoundFile(path: camera.clips[0].file.path, folders: [])
            model.media.videos.show([FoundFile(path: "/a.mp4", folders: ["Camera Videos"]), sea, FoundFile(path: "/z.mp4", folders: [])])
            model.move(to: 2); model.press(.playPause); #expect(model.media.video.file == sea)
            model.press(.menu); model.media.videos.show([]); model.move(to: 0); model.press(.select)
            #expect(model.hold(.select)); model.turn(1); model.press(.select)
            #expect(model.popup?.title?.contains("2 videos") == true && camera.clips.count == 2)
            model.press(.select); #expect(camera.clips.isEmpty && model.rows.isEmpty)
            model.press(.menu); #expect(!model.titles.contains("Camera Videos"))
        }
    }

    @Test func askingAndProblems() async throws {
        try await camera { model, camera, film in
            camera.ask = { (false, false) }
            try model.choose("Video Camera")
            #expect(model.path.screen == .media(.cameraRoll) && model.note?.contains("macOS asks") == true)
            try await wait { camera.isAllowed == false }
            #expect(model.path.screen == .media(.cameraRoll) && model.note?.contains("System Settings, Privacy & Security, Camera") == true && !film.isOn)
            // Without the microphone it films in silence, and says so.
            camera.ask = { (true, false) }
            try await open(model)
            #expect(film.isOn && model.message?.contains("no sound") == true)
            // Someone who has gone on while macOS was asking isn't called back.
            _ = model.hold(.menu)
            camera.ask = { try? await Task.sleep(for: .milliseconds(100)); return (true, true) }
            try model.choose("Video Camera"); _ = model.hold(.menu)
            try await Task.sleep(for: .milliseconds(250))
            #expect(model.path.screen == .main && !film.isOn)
            // Unplugged: what there is stays.
            camera.ask = { (true, true) }
            try await open(model)
            model.press(.select); film.end()
            #expect(camera.state == .idle && camera.clips.count == 1 && model.message?.contains("is saved") == true && model.path.screen == .media(.camera))
            model.press(.select); film.end(isSaved: false)
            #expect(camera.state == .idle && camera.clips.count == 1 && model.message?.contains("failed") == true)
            // Another app has the camera.
            film.works = false
            _ = model.hold(.menu); try model.choose("Video Camera")
            try await wait { model.message?.contains("couldn't start") == true }
            #expect(model.path.screen == .media(.cameraRoll) && !film.isOn)
        }
    }

    @Test func nothingFilmsUnseen() async throws {
        try await camera { model, camera, film in
            try await open(model); model.press(.select)
            _ = model.hold(.playPause)  // switches off
            #expect(!film.isOn && camera.state == .idle && camera.clips.count == 1 && model.path.screen == .media(.cameraRoll))
            model.press(.select)  // only wakes it
            try await open(model); model.stopFilming()
            #expect(!film.isOn && model.path.screen == .media(.cameraRoll))
            _ = model.hold(.menu)
            model.player = .classic
            #expect(!model.titles.contains("Video Camera"))
            model.open(.mainMenu); #expect(!model.titles.contains("Video Camera"))
        }
    }
}
