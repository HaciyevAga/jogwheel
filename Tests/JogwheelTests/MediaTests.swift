import AppKit
import AVFoundation
import SwiftUI
import Testing
@testable import Jogwheel

/// A folder that is gone when the test ends. Settings that the test changes go back to what they were.
nonisolated final class Box {
    let url = URL(filePath: "/private/tmp").appending(path: "jogwheel-\(UUID())")
    private let before: [(String, Any?)]

    init(keeping keys: String...) throws {
        before = keys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    deinit {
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
}
