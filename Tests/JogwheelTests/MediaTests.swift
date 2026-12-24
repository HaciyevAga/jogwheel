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
        try Studio.rehearse(model.files.sound)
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
    func film(_ path: String, seconds: Double = 2, color: NSColor = .systemTeal, width: Int = 320, height: Int = 160, rate: Double? = nil) async throws {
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
        let rate = rate ?? (seconds > 5 ? 1 : 10)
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
        try Studio.rehearse(model.files.sound)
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

extension Box {
    /// A picture of one color.
    static func picture(_ color: NSColor, width: Int, height: Int, as type: NSBitmapImageRep.FileType = .jpeg) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: type, properties: [:])!
    }
    @discardableResult func photo(_ path: String, _ color: NSColor = .systemTeal, width: Int = 300, height: Int = 200) throws -> URL { try file(path, Self.picture(color, width: width, height: height)) }
}

@Suite(.serialized, .timeLimit(.minutes(1))) struct PhotoTests {
    func photos(_ paths: String...) async throws -> (box: Box, model: PlayerModel) {
        let box = try Box(keeping: "photosFolder", "source", "volume", "mainMenu")
        for path in paths { try box.photo("Pictures/\(path)") }
        let model = PlayerModel()
        model.media.photos.pick(try box.folder("Pictures"))
        try await wait { !model.media.photos.isScanning }
        return (box, model)
    }
    func file(_ path: String, in folders: String...) -> FoundFile { FoundFile(path: "/\((folders + [path]).joined(separator: "/"))", folders: folders) }

    @Test func subfoldersAreAlbums() {
        let files = [file("a.jpg"), file("b.jpg", in: "Rome"), file("c.jpg", in: "Rome", "Day 2"), file("d.jpg", in: "Sea")]
        let albums = PhotoAlbum.all(in: files)
        #expect(albums.map(\.name) == [nil, "Rome", "Sea"])
        #expect(albums.map { $0.photos.map(\.name) } == [["a", "b", "c", "d"], ["b", "c"], ["d"]])
        #expect(PhotoAlbum.all(in: []).isEmpty)
    }
    /// An iPhone saves each Live Photo as a photo and a short video.
    @Test func livePhotosCountOnce() {
        let files = [file("IMG_1.HEIC"), file("IMG_1.MOV"), file("IMG_2.MOV"), file("IMG_1.MOV", in: "Other")]
        #expect(PhotoAlbum.all(in: files)[0].photos == [files[0], files[2], files[3]])
    }
    @Test func theMenuListsAlbums() async throws {
        let (box, model) = try await photos("one.jpg", "Rome/two.jpg", "Rome/three.jpg")
        model.rows.first { $0.title == "Photos" }!.action()
        #expect(model.rows.map(\.title) == ["All Photos", "Settings", "Rome"] && model.rows.map(\.detail) == ["3", "", "2"])
        model.turn(2); model.press(.select)
        #expect(model.path.screen == .media(.album("Rome")) && model.path.screen.title == "Rome")
        _ = box
    }
    @Test func theWheelAndTheButtonsMoveThroughThumbnails() async throws {
        let (box, model) = try await photos()
        let files = (0..<103).map { file("\($0).jpg") }
        model.media.photos.show(files)
        model.open(.media(.album(nil)))
        model.turn(7); #expect(model.path.selected == 7)
        model.press(.next); #expect(model.path.selected == 27)  // twenty to a screen
        model.press(.previous); #expect(model.path.selected == 7)
        #expect(model.hold(.next) && model.path.selected == 102)
        model.press(.select)
        #expect(model.path.screen == .media(.photo(nil)) && model.photo == files[102])
        model.turn(-1); model.press(.previous); #expect(model.photo == files[100])
        model.press(.menu)
        #expect(model.path.screen == .media(.album(nil)) && model.path.selected == 100)  // the photo just seen
        #expect(model.hold(.previous) && model.path.selected == 0)
        _ = box
    }
    @Test func spinningIsFastInALargeAlbum() async throws {
        let (box, model) = try await photos()
        model.media.photos.show((0..<5000).map { file("\($0).jpg") })
        model.open(.media(.album(nil)))
        for i in 0..<48 { model.spin(1, at: Double(i) / 48) }
        #expect(model.path.selected > 200)
        _ = box
    }
    @Test func thumbnailsScrollByWholeLines() {
        let screen = Screen.media(.album(nil))
        for count in [0, 1, 19, 20, 21, 103] {
            var path = MenuPath()
            path.open(screen)
            for step in [1, 7, 20, 20, -3, 99, -40, 6, -99, 18] {
                path.move(by: step, of: count)
                let top = path.top(of: count)
                #expect(top % 5 == 0 && top <= path.selected && path.selected < top + screen.fits, "\(count) \(step)")
                #expect(top == 0 || top + screen.fits < count + 5, "no empty line below")
            }
        }
        var path = MenuPath()
        path.open(screen)
        path.move(by: 19, of: 103); #expect(path.top(of: 103) == 0)
        path.move(by: 1, of: 103); #expect(path.top(of: 103) == 5)
        path.move(by: -15, of: 103); #expect(path.top(of: 103) == 5)
        path.move(by: -1, of: 103); #expect(path.top(of: 103) == 0)
    }
    @Test func onlyTheLatestPicturesAreKept() async throws {
        let box = try Box(), pictures = PhotoPictures(side: 100, keeping: 10)
        let files = try (0..<40).map { FoundFile(path: try box.photo("\($0).jpg", width: 900, height: 600).path, folders: []) }
        for file in files {
            let picture = try #require(await pictures.load(file))
            #expect(picture.width == 100 && picture.height < 70)
        }
        #expect(files.count { pictures.ready($0) != nil } <= 10 && pictures.ready(files[39]) != nil)
        #expect(await pictures.load(file("gone.jpg")) == nil)
    }
    @Test func videosShowTheirFirstPicture() async throws {
        let box = try Box()
        try await box.film("film.mp4", seconds: 0.5)
        let still = try #require(await PhotoPictures(side: 100, keeping: 10).load(FoundFile(path: box.url.path + "/film.mp4", folders: [])))
        #expect(still.width == 100 && still.height == 50)
    }
    /// Many cameras put black bars into the small picture inside a photo, to make it 4:3.
    @Test func smallPicturesWithBlackBarsAreNotUsed() async throws {
        let box = try Box(), small4by3 = Box.picture(.black, width: 160, height: 120), photo = Box.picture(.white, width: 1200, height: 800)
        func number(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> ($0 * 8) & 0xFF) }) }
        func entry(_ tag: Int, _ type: Int, _ value: Int) -> Data { number(tag, 2) + number(type, 2) + number(1, 4) + number(value, 4) }
        // EXIF: one list about the photo, then one about the small picture, then the small picture itself.
        var exif = Data("Exif\0\0II*\0".utf8) + number(8, 4) + number(1, 2) + entry(0x0112, 3, 1) + number(26, 4)
        exif += number(3, 2) + entry(0x0103, 3, 6) + entry(0x0201, 4, 68) + entry(0x0202, 4, small4by3.count) + number(0, 4) + small4by3
        let length = exif.count + 2
        let file = try box.file("camera.jpg", photo.prefix(2) + Data([0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)]) + exif + photo.dropFirst(2))
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)!
        let inside = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceThumbnailMaxPixelSize: 100] as CFDictionary)
        #expect(inside?.height == 75)  // the file is as meant
        let small = try #require(await PhotoPictures(side: 100, keeping: 10).load(FoundFile(path: file.path, folders: [])))
        let middle = try #require(NSBitmapImageRep(cgImage: small).colorAt(x: small.width / 2, y: small.height / 2))
        #expect(middle.brightnessComponent > 0.9 && small.width == 100 && small.height < 70)
    }
}

@Suite(.serialized, .timeLimit(.minutes(1))) struct PhotoShowTests {
    func model(_ names: [String] = ["a.jpg", "b.jpg", "c.jpg"]) throws -> (box: Box, model: PlayerModel) {
        let box = try Box(keeping: "photosFolder", "source", "volume", "slideTime", "slideRepeat", "slideShuffle", "slideTransition", "slideMusic", "brightness")
        let model = PlayerModel()
        try Studio.rehearse(model.files.sound)
        model.files.setVolume(0)
        model.media.photos.show(try names.map { FoundFile(path: try box.photo("Pictures/Sea/\($0)").path, folders: ["Sea"]) })
        return (box, model)
    }
    func name(_ model: PlayerModel) -> String? { model.photo?.name }

    @Test func playOnAnAlbumShowsAllOfItAndLeadsBack() async throws {
        let (box, model) = try model()
        model.media.show.second = .milliseconds(20)
        model.media.show.time = 2
        model.open(.media(.photos))
        model.turn(1); model.press(.playPause)
        #expect(!model.media.show.isOn)  // on Settings, Play is the music's
        model.turn(1); model.press(.playPause)
        #expect(model.path.screen == .media(.photo("Sea")) && model.media.show.isPlaying && name(model) == "a")
        var seen: [String] = []
        try await wait { if let name = name(model), seen.last != name, model.media.show.isOn { seen.append(name) }; return !model.media.show.isOn }
        #expect(seen == ["a", "b", "c"] && model.path.screen == .media(.photos) && model.path.selected == 2)
        _ = box
    }
    @Test func repeatStartsOver() async throws {
        let (box, model) = try model()
        model.media.show.repeats = true
        model.open(.media(.album("Sea"))); model.move(to: 2); model.press(.playPause)
        #expect(name(model) == "c")
        model.press(.next); #expect(name(model) == "a")
        model.press(.previous); #expect(name(model) == "c")
        model.press(.menu)
        #expect(model.path.screen == .media(.album("Sea")) && model.path.selected == 2 && !model.media.show.isOn)
        _ = box
    }
    @Test func shuffleShowsEveryPhotoOnceStartingWithTheChosenOne() throws {
        let (box, model) = try model((0..<9).map { "\($0).jpg" })
        model.media.show.shuffles = true
        model.open(.media(.album(nil))); model.move(to: 4); model.press(.playPause)
        var seen = [name(model)!]
        for _ in 0..<8 { model.press(.next); seen.append(name(model)!) }
        #expect(seen[0] == "4" && Set(seen).count == 9 && seen != seen.sorted())
        model.press(.next)
        #expect(!model.media.show.isOn && model.path.screen == .media(.album(nil)))
        _ = box
    }
    @Test func theWheelChangesVolumeAndBrightnessOnly() throws {
        let (box, model) = try model()
        model.choice = .files
        model.open(.media(.album(nil))); model.press(.select)
        #expect(!model.media.show.isOn)
        model.press(.select)  // on a full-screen photo, the centre button starts the slideshow
        #expect(model.media.show.isPlaying && name(model) == "a")
        model.turn(2); #expect(model.media.bar == .volume && model.volume == 6 && name(model) == "a")
        model.press(.select); model.turn(-3)
        #expect(model.media.bar == .brightness && model.backlight.brightness == 85 && model.volume == 6)
        model.press(.select); #expect(model.media.bar == nil && model.media.show.isPlaying)
        _ = box
    }
    @Test func pausingAlsoPausesTheMusic() throws {
        let (box, model) = try model()
        defer { model.files.stop() }
        model.files.play([try box.silence()])
        model.open(.media(.album(nil))); model.press(.playPause)
        #expect(model.media.show.isPlaying && model.nowPlaying?.isPlaying == true)
        model.press(.playPause)
        #expect(model.media.show.isOn && !model.media.show.isPlaying && model.nowPlaying?.isPlaying == false)
        model.press(.next); #expect(name(model) == "b" && !model.media.show.isPlaying)
        model.press(.playPause)
        #expect(model.media.show.isPlaying && model.nowPlaying?.isPlaying == true)
        model.press(.menu)
        #expect(model.nowPlaying?.isPlaying == true)
        // Paused by hand before, it stays that way.
        model.files.pause()
        model.press(.playPause); model.press(.playPause); model.press(.playPause)
        #expect(model.media.show.isPlaying && model.nowPlaying?.isPlaying == false)
    }
    @Test func itWaitsAtAVideo() async throws {
        let (box, model) = try model(["a.jpg", "c.jpg"])
        defer { model.files.stop() }
        try await box.film("Pictures/Sea/b.mp4", seconds: 60)
        let files = ["a.jpg", "b.mp4", "c.jpg"].map { FoundFile(path: box.url.appending(path: "Pictures/Sea/\($0)").path, folders: ["Sea"]) }
        model.media.photos.show(files)
        model.files.play([try box.silence()])
        model.media.show.second = .milliseconds(10)
        model.open(.media(.album(nil))); model.press(.playPause)
        try await wait { name(model) == "b" }
        try await Task.sleep(for: .milliseconds(120))
        #expect(name(model) == "b" && model.nowPlaying?.isPlaying == true)
        model.press(.playPause)
        #expect(model.path.screen == .media(.video) && model.media.video.isPlaying && model.nowPlaying?.isPlaying == false)
        model.press(.menu)
        #expect(name(model) == "b" && model.media.show.isOn && model.nowPlaying?.isPlaying == true)
        model.media.show.second = .seconds(1)
        model.press(.next); #expect(name(model) == "c" && model.media.show.isPlaying)
    }
    @Test func itGoesOnAfterAVideo() async throws {
        let (box, model) = try model(["a.jpg", "c.jpg"])
        try await box.film("Pictures/Sea/b.mp4", seconds: 1)
        model.media.photos.show(["a.jpg", "b.mp4", "c.jpg"].map { FoundFile(path: box.url.appending(path: "Pictures/Sea/\($0)").path, folders: ["Sea"]) })
        model.media.show.second = .seconds(60)
        model.open(.media(.album(nil))); model.press(.playPause)
        model.press(.next); model.press(.playPause)
        #expect(model.path.screen == .media(.video))
        try await wait { model.path.screen == .media(.photo(nil)) }
        #expect(name(model) == "c" && model.media.show.isPlaying)
    }
    @Test func itsMusicStartsWithoutLeavingThePhotos() throws {
        let (box, model) = try model()
        defer { model.files.stop() }
        let song = try box.silence()
        model.library.show([song])
        model.open(.media(.photoSettings))
        #expect(model.rows.map(\.title) == ["Time Per Slide", "Music", "Repeat", "Shuffle Photos", "Transitions", "Change Folder…", "Forget Folder"])
        #expect(model.rows.map(\.detail) == ["3 Seconds", "Now Playing", "Off", "Off", "Cross Fade", "", ""])
        model.open(.media(.slideMusic))
        #expect(model.rows.map(\.title).starts(with: ["Now Playing", "Off", "My Files"]) && model.rows[0].detail == "✓")
        model.move(to: 2); model.press(.select)
        #expect(model.rows[2].detail == "✓" && PlayerModel().media.show.music == .files("My Files"))
        model.open(.media(.album(nil))); model.press(.playPause)
        #expect(model.path.screen == .media(.photo(nil)) && model.media.show.isPlaying)
        #expect(model.files.nowPlaying?.title == "Silence" && model.files.nowPlaying?.isPlaying == true)
        model.press(.menu)
        // Off means quiet.
        model.media.show.music = .off
        model.press(.playPause)
        #expect(model.media.show.isPlaying && model.files.nowPlaying?.isPlaying == false)
    }
    @Test func settingsAreRemembered() throws {
        let (box, model) = try model()
        func pick(_ row: Int) { model.move(to: row); model.press(.select) }
        model.open(.media(.photoSettings))
        pick(0); pick(3); model.press(.menu)
        pick(2); pick(3)
        pick(4); pick(4); model.press(.menu)
        #expect(model.rows.prefix(5).map(\.detail) == ["10 Seconds", "Now Playing", "On", "On", "Wipe"])
        let again = PlayerModel().media.show
        #expect(again.time == 10 && again.repeats && again.shuffles && again.transition == .wipe)
        _ = box
    }
    @Test func switchingOffPausesIt() throws {
        let (box, model) = try model()
        model.open(.media(.album(nil))); model.press(.playPause)
        #expect(model.hold(.playPause) && !model.media.show.isPlaying)
        model.press(.playPause)
        #expect(!model.backlight.isOff && model.media.show.isOn && !model.media.show.isPlaying)
        _ = box
    }
}

@Suite(.serialized, .timeLimit(.minutes(1))) struct NotesTests {
    let font = CTFontCreateWithName("Helvetica" as CFString, 12, nil)

    @Test func linesBreakBetweenWords() {
        let lines = NoteText.lines(of: "One two three four five six seven\r\n\r\n\tLast", font: font, width: 100)
        #expect(lines.count > 3 && lines.suffix(2) == ["", "    Last"])
        #expect(lines.dropLast(2).joined(separator: " ") == "One two three four five six seven")
        for line in lines { #expect(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font])), nil, nil, nil) <= 100, "\(line)") }
        // A word longer than the screen is broken too, and nothing is lost.
        let long = String(repeating: "x", count: 100)
        #expect(NoteText.lines(of: long, font: font, width: 100).joined() == long)
    }
    @Test func readsTheUsualEncodings() throws {
        let box = try Box(), text = "Çay – 5 ₼, Ağ gəmi"
        #expect(NoteText.read(try box.file("a.txt", Data(text.utf8))) == text)
        #expect(NoteText.read(try box.file("b.txt", text.data(using: .utf16)!)) == text)
        #expect(NoteText.read(try box.file("c.txt", "Café".data(using: .windowsCP1252)!)) == "Café")
        #expect(NoteText.read(try box.file("d.txt")) == "")
        #expect(NoteText.read(box.url.appending(path: "gone.txt")) == nil)
    }
    @Test func aHugeFileIsCutAtALine() throws {
        let box = try Box(), file = try box.file("log.txt", Data(String(repeating: "Zeile für Zeile\n", count: 300_000).utf8))
        let text = try #require(NoteText.read(file))
        #expect(text.utf8.count <= NoteText.limit && text.utf8.count > NoteText.limit - 100 && text.hasSuffix("Zeile für Zeile"))
    }
    @Test func theWheelReadsANote() async throws {
        let box = try Box(keeping: "notesFolder", "mainMenu", "typeface")
        try box.file("Notes/Packing.txt", Data((1...40).map { "Line \($0)" }.joined(separator: "\n").utf8))
        try box.file("Notes/Trips/Short.txt", Data("Bread".utf8))
        let model = PlayerModel()
        model.media.notes.pick(box.url.appending(path: "Notes"))
        try await wait { !model.media.notes.isScanning }
        func open(_ title: String) throws { model.move(to: try #require(model.rows.firstIndex { $0.title == title }, "\(title)")); model.press(.select) }
        try open("Extras"); try open("Notes")
        #expect(model.rows.map(\.title) == ["Trips", "Packing", "Change Folder…", "Forget Folder"])
        try open("Packing")
        try await wait { !model.media.note.lines.isEmpty }
        #expect(model.path.screen.title == "Packing" && model.media.note.lines.count == 40)
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(3); #expect(model.path.selected == 3 && clicks == 1)
        model.turn(99); #expect(model.path.selected == 40 - NoteView.fits(.classic) && clicks == 2)  // the last line stays at the bottom
        model.turn(1); #expect(clicks == 2)
        model.press(.menu)
        try open("Trips"); try open("Short")
        try await wait { model.media.note.lines == ["Bread"] }
        model.turn(1); #expect(model.path.selected == 0 && clicks == 2)
    }
}

/// Where the media screens meet browsing and sound.
@Suite(.serialized, .timeLimit(.minutes(1))) struct MediaMeetingTests {
    let box: Box, model: PlayerModel
    init() async throws {
        box = try Box(keeping: "source", "volume", "videosFolder", "photosFolder", "brightness", "slideMusic")
        model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"), onTheGo: OnTheGo(file: box.url.appending(path: "playlists.json")))
        try Studio.rehearse(model.files.sound)
        try await box.film("Films/a.mp4", seconds: 60)
        model.media.videos.show([FoundFile(path: box.url.appending(path: "Films/a.mp4").path, folders: [])])
    }
    func playVideo() { model.open(.media(.videos([]))); model.press(.select) }

    @Test func aVideoKeepsTheVolumeLimit() {
        privately("volumeLimit", "volume") { model.files.volumeLimit = 40; model.files.setVolume(34) }
        playVideo()
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(1); #expect(model.files.volume == 37 && clicks == 1)
        model.turn(5); #expect(model.files.volume == 40 && abs(model.media.video.player.volume - 0.4) < 0.001 && clicks == 2)
        model.turn(1); #expect(model.files.volume == 40 && clicks == 2)  // at the limit nothing moves, so nothing clicks
    }
    @Test func musicGoesOnWhereAVideoStoppedIt() async throws {
        let sound = model.files.sound
        model.files.play([try box.silence()])
        try await Studio.listen(to: sound, for: 2)
        playVideo()
        let place = sound.currentTime
        #expect(!sound.isPlaying && place > 1.5)
        model.press(.select); model.turn(2)  // moves through the video, not the song
        #expect(sound.currentTime == place)
        model.press(.menu)
        #expect(sound.isPlaying && abs(sound.currentTime - place) < 0.2)
        try await Studio.listen(to: sound, for: 1)
        #expect(sound.currentTime > place + 0.5)
    }
    @Test func keepingPlayPressedSwitchesOffFromAnyScreen() throws {
        let song = try box.silence()
        model.library.show([song])
        model.open(.songs); #expect(model.hold(.select) && model.popup != nil)
        #expect(model.hold(.playPause) && model.backlight.isOff)
        // The button that wakes it chooses nothing.
        model.press(.select); #expect(!model.backlight.isOff && model.popup != nil && model.onTheGo.songs.isEmpty)
        model.press(.select); #expect(model.popup == nil && model.onTheGo.songs == [song.path])

        model.openSearch()
        #expect(model.hold(.playPause) && model.backlight.isOff)
        let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: "s", charactersIgnoringModifiers: "s", isARepeat: false, keyCode: 0)!
        #expect(!model.type(key) && model.search.text.isEmpty)
        model.press(.menu); #expect(!model.backlight.isOff && model.isTyping)
        #expect(model.type(key) && model.search.text == "s")
    }
    @Test func keepingTheCentreButtonPressedOffersNothingDuringAVideo() {
        playVideo()
        #expect(!model.hold(.select) && model.popup == nil)
        model.press(.select); #expect(model.media.bar == .position)
        model.press(.select); #expect(model.media.bar == .brightness)
    }
    @Test func onTheGoCanPlayAlongWithASlideshow() throws {
        let song = try box.silence()
        model.library.show([song])
        #expect(!model.slideMusicRows.map(\.title).contains("On-The-Go"))  // still empty
        model.onTheGo.add([song])
        try #require(model.slideMusicRows.first { $0.title == "On-The-Go" }).action()
        model.media.photos.show([FoundFile(path: try box.photo("Pictures/a.jpg").path, folders: [])])
        model.open(.media(.album(nil))); model.press(.playPause)
        #expect(model.files.nowPlaying?.isPlaying == true && model.path.screen == .media(.photo(nil)))
    }
}
