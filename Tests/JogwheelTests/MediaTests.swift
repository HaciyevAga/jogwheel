import AppKit
import AVFoundation
import SwiftUI
import Testing
@testable import Jogwheel

/// A folder that is gone when the test ends. Settings that the test changes go back to what they were.
final class Box {
    let url = URL(filePath: "/private/tmp").appending(path: "jogwheel-\(UUID())")
    private let before: [(String, Any?)]

    init(keeping keys: String...) throws {
        before = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    isolated deinit {
        for (key, value) in before { UserDefaults.standard.set(value, forKey: key) }
        try? FileManager.default.removeItem(at: url)
    }

    func folder(_ path: String) throws -> URL {
        let folder = url.appending(path: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
    @discardableResult func file(_ path: String, _ data: Data = Data()) throws -> URL {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file)
        return file
    }
}

extension Box {
    /// A real sound file with nothing to hear.
    func silence(_ path: String = "silence.wav", seconds: Int = 30) throws -> Track {
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!, file = url.appending(path: path)
        let nothing = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(seconds * 8000))!
        nothing.frameLength = nothing.frameCapacity
        try AVAudioFile(forWriting: file, settings: format.settings).write(from: nothing)
        return Track(path: file.path, modified: 0, title: "Silence", artist: "", album: "", number: 1, duration: Double(seconds))
    }
}

/// Real folders and bookmarks. Deleting a folder stands in for unplugging its drive.
@Suite struct PickedFoldersTests {
    @Test func aFolderOpensAgainAfterARestart() throws {
        let box = try Box(keeping: "testFolders1")
        PickedFolders(key: "testFolders1").replace(with: try box.folder("One"))
        let next = PickedFolders(key: "testFolders1")
        #expect(next.open.isEmpty)
        next.restore()
        #expect(next.open.map(\.lastPathComponent) == ["One"] && next.missing == 0)
    }
    @Test func anUnpluggedFolderComesBackWithoutARestart() throws {
        let box = try Box(keeping: "testFolders2"), drive = try box.folder("Drive")
        PickedFolders(key: "testFolders2").replace(with: drive)
        try FileManager.default.removeItem(at: drive)
        let folders = PickedFolders(key: "testFolders2")
        folders.restore()
        #expect(folders.open.isEmpty && folders.missing == 1)
        _ = try box.folder("Drive")
        folders.restore()
        folders.restore()
        #expect(folders.open.map(\.lastPathComponent) == ["Drive"] && folders.missing == 0)
    }
    /// Two entries can lead to one folder, once it has been moved.
    @Test func aFolderSavedTwiceIsNotMissing() throws {
        let box = try Box(keeping: "testFolders4"), folders = PickedFolders(key: "testFolders4")
        folders.replace(with: try box.folder("One"))
        let entry = try #require(UserDefaults.standard.array(forKey: "testFolders4")?.first)
        UserDefaults.standard.set([entry, entry], forKey: "testFolders4")
        let next = PickedFolders(key: "testFolders4")
        next.restore()
        #expect(next.open.count == 1 && next.missing == 0)
    }
    @Test func pickingAnotherFolderReplacesTheOldOne() throws {
        let box = try Box(keeping: "testFolders3"), folders = PickedFolders(key: "testFolders3")
        folders.replace(with: try box.folder("One"))
        folders.replace(with: try box.folder("Two"))
        #expect(folders.open.map(\.lastPathComponent) == ["Two"])
        let next = PickedFolders(key: "testFolders3")
        next.restore()
        #expect(next.open.map(\.lastPathComponent) == ["Two"])
        next.removeAll()
        #expect(next.open.isEmpty && next.missing == 0 && UserDefaults.standard.object(forKey: "testFolders3") == nil)
    }
}

/// Brightness, the backlight timer, and switching off.
@Suite(.serialized) struct BacklightTests {
    @Test func theWheelSetsTheBrightness() throws {
        let box = try Box(keeping: "brightness")
        defer { _ = box }
        let model = PlayerModel()
        #expect(model.backlight.brightness == 100 && model.backlight.shade == 0)
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.open(.settings)
        model.rows.first { $0.title == "Brightness" }!.action()
        #expect(model.path.screen == .media(.brightness))
        model.spin(1); #expect(model.backlight.brightness == 100 && clicks == 0)  // already at the end
        model.spin(-4); #expect(model.backlight.brightness == 80 && clicks == 1 && model.backlight.shade > 0)
        #expect(PlayerModel().backlight.brightness == 80)
        model.spin(-99)
        #expect(model.backlight.brightness == 0 && model.backlight.shade < 0.85)  // never too dark to find the way back
        model.press(.menu)
        #expect(model.path.screen == .settings)
    }

    /// Waits until something is true, for two seconds at most.
    func wait(until isTrue: () -> Bool) async throws { for _ in 0..<200 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) } }

    @Test func itGoesDarkAfterTheChosenTimeAndLightsUpAgain() async throws {
        let box = try Box(keeping: "backlight")
        defer { _ = box }
        let backlight = Backlight(second: .milliseconds(4))
        #expect(backlight.time == 0)
        backlight.light()
        try await Task.sleep(for: .milliseconds(60))
        #expect(backlight.isLit)  // Always On
        backlight.time = 5
        try await wait(until: { !backlight.isLit })
        #expect(!backlight.isLit && backlight.shade > 0.85)
        backlight.light()
        #expect(backlight.isLit && Backlight().time == 5)
    }
    @Test func aVideoKeepsItLit() async throws {
        let box = try Box(keeping: "backlight")
        defer { _ = box }
        let backlight = Backlight(second: .milliseconds(2))
        var isPlaying = true
        backlight.isNeeded = { isPlaying }
        backlight.time = 5
        try await Task.sleep(for: .milliseconds(80))
        #expect(backlight.isLit)
        isPlaying = false
        try await wait(until: { !backlight.isLit })
        #expect(!backlight.isLit)
    }
    @Test func theTimeIsPickedInSettings() throws {
        let box = try Box(keeping: "backlight")
        defer { _ = box }
        let model = PlayerModel()
        model.open(.settings)
        let row = model.rows.first { $0.title == "Backlight" }!
        #expect(row.detail == "Always On")
        row.action()
        #expect(model.rows.map(\.detail) == ["", "", "", "", "", "", "✓"] && model.rows.last?.title == "Always On")
        model.press(.select)
        #expect(model.backlight.time == 5 && model.rows[0].detail == "✓")
    }

    @Test func keepingPlayPressedSwitchesOff() throws {
        let box = try Box(keeping: "source", "volume"), model = PlayerModel()
        defer { model.files.stop() }
        model.files.setVolume(0)
        model.files.play([try box.silence()])
        model.open(.settings); model.move(to: 2)
        try #require(model.nowPlaying?.isPlaying == true)
        #expect(model.hold(.playPause))
        #expect(model.backlight.isOff && model.backlight.shade == 1 && model.nowPlaying?.isPlaying == false)
        #expect(!model.hold(.playPause) && model.backlight.isOff)  // still the same press
        // The wheel is not a button.
        model.turn(1)
        #expect(model.backlight.isOff && model.path.selected == 2)
        // The button that wakes it does nothing else.
        for button in [WheelButton.playPause, .menu, .select, .next, .previous] {
            model.backlight.switchOff()
            model.press(button)
            #expect(!model.backlight.isOff && model.path.screen == .settings && model.nowPlaying?.isPlaying == false)
        }
    }
    @Test func theHoldSwitchKeepsItOff() {
        let model = PlayerModel()
        #expect(model.hold(.playPause))
        model.isLocked = true
        model.press(.select)
        #expect(model.backlight.isOff && model.message != nil)
    }
}
