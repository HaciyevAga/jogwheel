import AppKit
import AVFoundation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import Testing
@testable import Jogwheel

/// Off by default. Set AUDIO_DIR to a folder of tagged songs, SNAPSHOT_DIR to save pictures of the screens,
/// MUSIC_CHECK=1 to read and quietly play your first Music playlist, WINDOW_CHECK=1 to briefly open the player over your windows.
nonisolated private func folder(_ name: String) -> URL? { ProcessInfo.processInfo.environment[name].map { URL(fileURLWithPath: $0) } }

@Suite(.serialized) struct ManualChecks {
    @Test(.enabled(if: folder("AUDIO_DIR") != nil)) func everyFormatReadsAndPlays() async throws {
        let tracks = AudioTags.scan([folder("AUDIO_DIR")!], known: [:])
        #expect(!tracks.isEmpty)
        for t in tracks.sorted(by: { $0.path < $1.path }) {
            let player = LocalPlayer()
            player.setVolume(0)
            player.play([t], startAt: 0, shuffled: .off)
            print("AUDIO", (t.path as NSString).lastPathComponent, "|", t.title, "|", t.artist, "|", t.album, "|", t.number, "|", clock(t.duration), "| art", await AudioTags.artwork(path: t.path)?.count ?? 0, "| plays", player.nowPlaying?.isPlaying ?? false)
            player.stop()
        }
    }

    @Test(.enabled(if: folder("MUSIC_CHECK") != nil)) func musicAppReadsAndPlays() async throws {
        let music = AppleMusicApp()
        #expect(await music.launch())
        await music.loadPlaylists()
        #expect(music.problem == nil && !music.isDenied && !music.isLoading)
        print("MUSIC playlists", music.playlists.count)
        let list = try #require(music.playlists.first, "Music has no songs to test with")
        await music.open(list.id)
        print("MUSIC songs", music.songs.count)
        #expect(Set(music.songs).count == music.songs.count)
        // A song long enough to move around in.
        var found: Int?
        for (i, song) in music.songs.prefix(20).enumerated() where found == nil {
            #expect(await music.play(playlist: list.id, song: song.id))
            #expect(music.nowPlaying?.title == song.name)
            if (music.nowPlaying?.duration ?? 0) > 60 { found = i }
        }
        let i = try #require(found, "No song is over a minute long")
        music.setActive(true)
        music.seek(to: 20)
        try await Task.sleep(for: .seconds(2))
        let now = try #require(music.nowPlaying)
        #expect(now.isPlaying && now.position(at: .now) >= 20 && now.position(at: .now) < 30)
        if case .appleMusic(let id) = now.artwork { print("MUSIC cover bytes", await music.artwork(of: id)?.count ?? 0) }
        let volume = try #require(music.volume)
        music.setVolume(volume - 7)
        try await Task.sleep(for: .seconds(3))
        #expect(music.volume == volume - 7)
        music.setVolume(volume)
        if i + 1 < music.songs.count {
            // Playing on by itself, then going back, then on again with the button.
            music.seek(to: now.duration - 3)
            try await Task.sleep(for: .seconds(1))
            func waitFor(_ index: Int) async throws -> Bool {
                for _ in 0..<60 { if music.nowPlaying?.title == music.songs[index].name { return true }; try await Task.sleep(for: .milliseconds(100)) }
                return false
            }
            #expect(try await waitFor(i + 1))
            music.previous()
            #expect(try await waitFor(i))
            music.next()
            #expect(try await waitFor(i + 1))
        }
        music.pause()
        try await Task.sleep(for: .seconds(1))
        #expect(music.nowPlaying?.isPlaying != true && music.volume == volume)
        music.setActive(false)
    }

    /// Needs another app in front, such as the terminal this runs in.
    @Test(.enabled(if: folder("WINDOW_CHECK") != nil)) func opensAboveOtherAppsWithoutKeepOnTop() async throws {
        let panel = DevicePanel(model: PlayerModel())
        panel.level = .normal
        panel.show()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let normal = windows.filter { $0[kCGWindowLayer as String] as? Int == 0 }.compactMap { $0[kCGWindowNumber as String] as? Int }
        #expect(normal.count > 1 && normal.first == panel.windowNumber)
    }

    /// A silent song with a cover next to it, both made here, so no one else's files are needed.
    private func silentSong(in folder: URL) throws -> Track {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
        let song = folder.appending(path: "song.wav"), seconds = 213
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000)!
        silence.frameLength = 8000
        let file = try AVAudioFile(forWriting: song, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        for _ in 0..<seconds { try file.write(from: silence) }
        try drawCover(sky: [.orange, .pink, .indigo], sun: .yellow, sea: .indigo, in: folder)
        return Track(path: song.path, modified: 0, title: "Harbour Lights", artist: "Mara Quill", album: "Low Tide", number: 1, duration: Double(seconds))
    }

    private func drawCover(sky: [Color], sun: Color, sea: Color, in folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cover = ImageRenderer(content: ZStack {
            LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            Circle().fill(sun).frame(width: 110).offset(y: 10)
            Rectangle().fill(sea).frame(height: 110).offset(y: 95)
        }.frame(width: 300, height: 300))
        try NSBitmapImageRep(cgImage: cover.cgImage!).representation(using: .png, properties: [:])!.write(to: folder.appending(path: "cover.png"))
    }

    @Test(.enabled(if: folder("SNAPSHOT_DIR") != nil)) func pictures() async throws {
        // Pictures never show the playlists of whoever takes them.
        // Finder stands in for Music, because it always runs. It is never asked anything.
        let spotify = FakeSpotify(), lists = ["Road Trip", "Focus", "Songs for a Long Winter Evening"].map { AppleMusicApp.Playlist(id: $0, name: $0) }
        let model = spotify.model(music: AppleMusicApp(bundleID: "com.apple.finder", playlists: lists)), before = (model.choice, model.typeface, model.files.shuffle, model.files.repeatMode, model.files.volume!, model.color)
        let temporary = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        defer {
            model.files.stop()
            (model.choice, model.typeface, model.files.shuffle, model.files.repeatMode) = (before.0, before.1, before.2, before.3)
            model.files.setVolume(before.4)
            model.color = before.5
            try? FileManager.default.removeItem(at: temporary)
        }
        model.typeface = ProcessInfo.processInfo.environment["FONT"].flatMap(Typeface.init) ?? .chicago
        model.power.battery = Battery([["Type": "InternalBattery", "Current Capacity": 80, "Max Capacity": 100, "Power Source State": "Battery Power"]])
        func battery(_ left: Int, _ state: String, charging: Bool = false) {
            model.power.battery = Battery([["Type": "InternalBattery", "Current Capacity": left, "Max Capacity": 100, "Power Source State": state, "Is Charging": charging]])
        }
        let names = [("Ağ gəmi", "Dəniz", "Xəzər"), ("A Very Long Song Title That Keeps Going Past the Edge", "Somebody", "Album"), ("Compass", "Mara Quill", "Low Tide"),
                     ("Fog Signal", "The Pilots", "North"), ("Knots", "The Pilots", "North"), ("Lanterns", "Mara Quill", "Low Tide"), ("Undertow", "Dəniz", "Xəzər"),
                     ("Embers", "Mara Quill", "Songs from the Lighthouse at the End of the World"), ("Drift", "Mara Quill", "Salt")]
        let song = try silentSong(in: temporary.appending(path: "Low Tide"))
        // "Album" stays without a cover.
        for (album, sky, sun, sea) in [("Xəzər", [.cyan, .blue], .white, .teal), ("North", [.black, .indigo, .green], .mint, .black), ("Salt", [.white, .gray], .red, .black),
                                       ("Songs from the Lighthouse at the End of the World", [.purple, .orange], .yellow, .brown)] as [(String, [Color], Color, Color)] {
            try drawCover(sky: sky, sun: sun, sea: sea, in: temporary.appending(path: album))
        }
        model.library.show([song] + names.enumerated().map { i, n in
            Track(path: temporary.appending(path: "\(n.2)/\(i).mp3").path, modified: 0, title: n.0, artist: n.1, album: n.2, number: i + 2, duration: 200)
        })
        var count = 0
        /// With a desktop color, the player is pictured in front of a plain window of that color.
        func shot(_ name: String, on desktop: NSColor? = nil) async throws {
            count += 1
            let window = DevicePanel(model: model)
            // On the sharpest screen, for the best picture.
            if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) { window.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY - 230)) }
            window.orderFrontRegardless()
            let area = desktop == nil ? window.frame : window.frame.insetBy(dx: -40, dy: -40)
            let backdrop = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
            backdrop.isReleasedWhenClosed = false
            backdrop.backgroundColor = desktop
            backdrop.level = window.level
            if desktop != nil { backdrop.orderFrontRegardless(); window.orderFrontRegardless() }
            defer { window.orderOut(nil); backdrop.orderOut(nil) }
            try await Task.sleep(for: .milliseconds(300))  // covers load in the background
            // The real, composited windows. An app may photograph its own windows without permission.
            let content = try await SCShareableContent.currentProcess
            func shown(_ window: NSWindow) throws -> SCWindow { try #require(content.windows.first { $0.windowID == CGWindowID(window.windowNumber) }) }
            let settings = SCStreamConfiguration()
            settings.width = Int(area.width) * 2
            settings.height = Int(area.height) * 2
            settings.showsCursor = false
            settings.ignoreShadowsSingleWindow = true
            settings.colorSpaceName = CGColorSpace.sRGB
            var filter = SCContentFilter(desktopIndependentWindow: try shown(window))
            if desktop != nil {
                let id = window.screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
                let display = try #require(content.displays.first { $0.displayID == id })
                filter = SCContentFilter(display: display, including: [try shown(backdrop), try shown(window)])
                let place = try shown(backdrop).frame
                settings.sourceRect = place.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            }
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
            let rep = NSBitmapImageRep(cgImage: image)
            try rep.representation(using: .png, properties: [:])!.write(to: folder("SNAPSHOT_DIR")!.appending(path: String(format: "%02d-%@.png", count, name)))
        }
        func screen(_ screen: Screen, row: Int = 0, _ name: String) async throws {
            model.open(screen); model.move(to: row)
            try await shot(name)
            model.press(.menu)
        }
        model.choice = .auto
        try await shot("main")
        try await screen(.nowPlaying, "nothing-playing")
        try await screen(.music, "music")
        let load = await spotify.start { await model.account.loadPlaylists() }
        spotify.reply(to: "me/playlists", 200, FakeSpotify.playlists); await load.value
        try await screen(.playlists, row: 1, "playlists")
        try await screen(.artists, row: 1, "artists")
        try await screen(.artist("Mara Quill"), "artist")
        try await screen(.albums, row: 1, "albums")
        try await screen(.albums, row: 5, "albums-end")
        try await screen(.album("Low Tide", by: nil), row: 1, "album")
        try await screen(.songs, row: 5, "songs")
        try await screen(.songs, row: 0, "songs-long-title")
        try await screen(.appleMusic, "apple-music")
        try await screen(.spotify, "spotify")
        try await screen(.source, "source")
        battery(15, "Battery Power")
        try await screen(.settings, row: 1, "settings")
        battery(80, "AC Power", charging: true)
        try await screen(.settings, row: 99, "settings-end")
        battery(100, "AC Power")
        try await screen(.mainMenu, row: 1, "main-menu-choices")
        try await screen(.about, "about")
        battery(80, "Battery Power")
        try await screen(.color, row: 1, "color")
        model.system.accept(SystemReport(app: "browser", playing: true, title: "Fog Signal", artist: "The Pilots", album: "North", duration: 213, elapsed: 80, age: 0))
        try await screen(.nowPlaying, "playing-browser")
        model.system.accept(SystemReport(app: "browser", playing: false, title: "Fog Signal", artist: "The Pilots", album: "North", duration: 213, elapsed: 80, age: 0))
        model.choice = .files
        model.files.setVolume(60)
        model.files.shuffle = .off
        model.files.repeatMode = .all
        model.files.play([song, song], startAt: 0)
        model.files.seek(to: 80)
        try await screen(.nowPlaying, "playing-file")
        model.open(.nowPlaying)
        model.turn(1)
        try await shot("playing-volume")
        model.press(.select); model.turn(4)
        try await shot("playing-moving-through-song")
        model.press(.select); model.turn(1)
        try await shot("playing-shuffle")
        model.turn(1)
        try await shot("playing-shuffle-albums")
        model.press(.menu); model.press(.menu)
        model.isLocked = true
        try await shot("main-with-cover-on-hold")
        model.isLocked = false
        model.library.show((0..<520).map { Track(path: "\($0)", modified: 0, title: "\(Character(UnicodeScalar(65 + $0 / 20)!)) song \($0)", artist: "Mara Quill", album: "", number: 0, duration: 1) })
        model.open(.songs)
        for i in 0...40 { model.spin(1, at: Double(i) / 48) }
        try await shot("letter")
        model.press(.menu)
        for color in BodyColor.allCases {
            model.color = color
            try await shot("\(color)-on-light", on: NSColor(white: 0.93, alpha: 1))
            try await shot("\(color)-on-dark", on: NSColor(white: 0.09, alpha: 1))
        }
        model.color = .silver
        model.show("A music folder isn't available. Reconnect its drive, or add it again in Settings.")
        try await shot("message")
    }
}
