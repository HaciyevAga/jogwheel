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

/// Waits until something is true, for two seconds at most.
func wait(until isTrue: () -> Bool) async throws { for _ in 0..<200 where !isTrue() { try await Task.sleep(for: .milliseconds(10)) } }

@Suite struct FileLibraryTests {
    @Test func findsFilesInFoldersInOrder() throws {
        let box = try Box()
        for name in ["b10.mp4", "b9.MOV", "Trips/Rome/walk.m4v", "Trips/sea.mp4", "notes.txt", ".hidden.mp4", "Library.photoslibrary/inside.mov", "Empty/readme.md"] { try box.file(name) }
        let found = try #require(FileLibrary.scan(box.url, for: FileKind.videos.extensions))
        #expect(found.map(\.name) == ["b9", "b10", "walk", "sea"])
        #expect(found.map(\.folders) == [[], [], ["Trips", "Rome"], ["Trips"]])
        #expect(FileLibrary.scan(box.url.appending(path: "Gone"), for: ["mp4"]) == nil)
    }
    @Test(.timeLimit(.minutes(1))) func aDriveThatComesAndGoesIsNotForgotten() async throws {
        let box = try Box(keeping: "notesFolder"), drive = try box.folder("Drive")
        try box.file("Drive/one.txt")
        let library = FileLibrary(.notes)
        library.pick(drive)
        try await wait { !library.isScanning }
        #expect(library.files.map(\.name) == ["one"])
        try FileManager.default.removeItem(at: drive)
        library.refresh(); try await wait { !library.isScanning }
        #expect(library.files.isEmpty && library.folders.missing == 1)
        library.refresh()
        #expect(library.folders.missing == 1 && !library.isScanning)
        try box.file("Drive/one.txt"); try box.file("Drive/two.txt")
        library.refresh(); try await wait { !library.isScanning }
        #expect(library.files.map(\.name) == ["one", "two"] && library.folders.missing == 0)
        library.forget()
        #expect(library.files.isEmpty && library.folders.open.isEmpty)
    }
}

extension Box {
    /// A short film of one color, twice as wide as it is high.
    func film(_ path: String, seconds: Double = 2, color: NSColor = .systemTeal, width: Int = 320, height: Int = 160) async throws {
        let place = url.appending(path: path)
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: place, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var picture: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &picture)
        let buffer = try #require(picture)
        CVPixelBufferLockBaseAddress(buffer, [])
        let canvas = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        canvas.setFillColor(color.cgColor)
        canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        canvas.setFillColor(.white)
        canvas.fillEllipse(in: CGRect(x: width / 2 - height / 4, y: height / 4, width: height / 2, height: height / 2))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        let rate = seconds > 5 ? 1.0 : 10.0
        for i in 0...Int(seconds * rate) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
            #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(rate))))
        }
        input.markAsFinished()
        await writer.finishWriting()
    }
}

@Suite(.serialized, .timeLimit(.minutes(1))) struct VideoTests {
    /// Holding on to the box keeps its folder.
    func videos(_ paths: String..., seconds: Double = 60) async throws -> (box: Box, model: PlayerModel) {
        let box = try Box(keeping: "videosFolder", "source", "volume", "mainMenu", "fitToScreen", "brightness")
        for path in paths { try await box.film("Films/\(path)", seconds: seconds) }
        let model = PlayerModel()
        model.files.setVolume(0)
        model.media.videos.pick(box.url.appending(path: "Films"))
        try await wait { !model.media.videos.isScanning }
        return (box, model)
    }
    func open(_ title: String, _ model: PlayerModel) throws {
        model.move(to: try #require(model.rows.firstIndex { $0.title == title }, "\(title)"))
        model.press(.select)
    }

    @Test func theUserPicksAFolderFirst() throws {
        let box = try Box(keeping: "videosFolder", "mainMenu"), model = PlayerModel()
        var asked: FileKind?
        model.chooseMediaFolder = { asked = $0.kind }
        try open("Videos", model)
        #expect(model.rows.map(\.title) == ["Choose Folder…"] && model.note != nil)
        model.press(.select)
        #expect(asked == .videos)
        _ = box
    }
    @Test func foldersAreBrowsedAndPlayStartsTheHighlightedVideo() async throws {
        let (box, model) = try await videos("Trips/Rome.mp4", "Trips/Sea.mp4", "Dog.mp4", seconds: 1)
        try open("Videos", model)
        #expect(model.rows.map(\.title) == ["Trips", "Dog", "Settings"] && model.rows.map(\.opens) == [true, false, true])
        try open("Trips", model)
        #expect(model.path.screen.title == "Trips" && model.rows.map(\.title) == ["Rome", "Sea"])
        model.turn(1); model.press(.playPause)
        #expect(model.path.screen == .media(.video) && model.media.video.file?.name == "Sea" && model.media.video.isPlaying)
        model.press(.previous); #expect(model.media.video.file?.name == "Rome")
        model.press(.next); model.press(.next); #expect(model.media.video.file?.name == "Sea")
        model.press(.playPause); #expect(!model.media.video.isPlaying)
        model.press(.menu)
        #expect(model.path.screen == .media(.videos(["Trips"])) && model.media.video.file == nil && model.path.selected == 1)
        _ = box
    }
    @Test func theCentreButtonChangesWhatTheWheelDoes() async throws {
        let (box, model) = try await videos("Film.mp4")
        try open("Videos", model); try open("Film", model)
        try await wait { model.media.video.duration > 0 }
        model.press(.playPause)
        model.turn(2); #expect(model.media.bar == .volume && model.files.volume == 6 && model.media.video.player.volume == 0.06)
        model.press(.select); #expect(model.media.bar == .position)
        model.turn(2)
        #expect(model.media.video.position >= 9.9 && model.media.video.position < 12)
        model.turn(99); #expect(abs(model.media.video.position - model.media.video.duration + 1) < 0.1)
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(1); #expect(clicks == 0)  // already at the end
        model.press(.select); model.turn(-2)
        #expect(model.media.bar == .brightness && model.backlight.brightness == 90 && clicks == 1)
        model.press(.select); #expect(model.media.bar == nil)
        #expect(model.hold(.previous) && model.media.bar == .position)
        _ = box
    }
    @Test func musicPausesWhileAVideoPlays() async throws {
        let (box, model) = try await videos("Film.mp4")
        defer { model.files.stop() }
        model.files.play([try box.silence()])
        try open("Videos", model); try open("Film", model)
        #expect(model.files.nowPlaying?.isPlaying == false && model.media.video.isPlaying)
        // A media key starts the music again: then the video waits.
        model.files.playPause()
        #expect(!model.media.video.isPlaying)
        model.files.pause()
        #expect(model.hold(.menu) && model.path.screen == .main)
        #expect(model.files.nowPlaying?.isPlaying == true && model.media.video.file == nil)
        // Music that was paused stays paused.
        model.files.pause()
        try open("Videos", model); try open("Film", model); model.press(.menu)
        #expect(model.files.nowPlaying?.isPlaying == false)
    }
    @Test func switchingOffPausesTheVideo() async throws {
        let (box, model) = try await videos("Film.mp4")
        try open("Videos", model); try open("Film", model)
        #expect(model.hold(.playPause) && !model.media.video.isPlaying)
        model.press(.playPause)
        #expect(!model.backlight.isOff && !model.media.video.isPlaying && model.path.screen == .media(.video))
        _ = box
    }
    @Test func theEndLeadsBackEvenOnHold() async throws {
        let (box, model) = try await videos("Film.mp4", seconds: 0.4)
        try open("Videos", model); try open("Film", model)
        model.isLocked = true
        try await wait { model.path.screen != .media(.video) }
        #expect(model.path.screen == .media(.videos([])) && !model.media.video.isPlaying)
        _ = box
    }
    @Test func aBrokenVideoSaysSo() async throws {
        let (box, model) = try await videos()
        try box.file("Films/Broken.mp4", Data("no film".utf8))
        model.media.videos.pick(box.url.appending(path: "Films"))
        try await wait { !model.media.videos.isScanning }
        try open("Videos", model); try open("Broken", model)
        try await wait { model.message != nil }
        #expect(model.message == "This video won't play." && model.path.screen == .media(.videos([])))
    }
    @Test func fitToScreenIsRemembered() async throws {
        let (box, model) = try await videos("Film.mp4", seconds: 1)
        try open("Videos", model); try open("Settings", model)
        #expect(model.rows.map(\.title) == ["Fit to Screen", "Change Folder…", "Forget Folder"] && model.rows[0].detail == "Off")
        model.press(.select)
        #expect(model.rows[0].detail == "On" && PlayerModel().media.video.fitsToScreen)
        try open("Forget Folder", model)
        #expect(model.path.screen == .media(.videos([])) && model.rows.map(\.title) == ["Choose Folder…"])
        _ = box
    }
}
