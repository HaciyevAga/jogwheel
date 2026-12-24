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
