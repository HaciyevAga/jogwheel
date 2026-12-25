import AppKit
import AVFoundation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import Testing
@testable import Jogwheel

/// Off by default. Set AUDIO_DIR to a folder of tagged songs, SNAPSHOT_DIR to save pictures of the screens (ONLY=sound for those whose name has "sound";
/// those of the Extras menu are in ExtrasPictures.swift), PHOTOS_DIR to spin through a folder of many photos and measure it,
/// MUSIC_CHECK=1 to read and quietly play your first Music playlist, WINDOW_CHECK=1 to briefly open the player over your windows,
/// PLAYER=tall to picture another player than the classic, by its id,
/// README_DIR to remake the README's pictures and videos (see ReadmePictures below).
nonisolated private func folder(_ name: String) -> URL? { ProcessInfo.processInfo.environment[name].map { URL(fileURLWithPath: $0) } }

@Suite(.serialized) struct ManualChecks {
    @Test(.enabled(if: folder("AUDIO_DIR") != nil)) func everyFormatReadsAndPlays() async throws {
        let tracks = AudioTags.scan([folder("AUDIO_DIR")!], known: [:])
        #expect(!tracks.isEmpty)
        for t in tracks.sorted(by: { $0.path < $1.path }) {
            let player = LocalPlayer(), volume = player.volume!
            player.setVolume(0)
            defer { player.setVolume(volume) }
            player.play([t], startAt: 0, shuffled: .off)
            try await Task.sleep(for: .milliseconds(400))
            #expect(player.sound.currentTime > 0.2, "\(t.path) doesn't play")
            print("AUDIO", (t.path as NSString).lastPathComponent, "|", t.title, "|", t.artist, "|", t.album, "|", t.number, "|", clock(t.duration), "| art", await AudioTags.artwork(path: t.path)?.count ?? 0, "| lyrics", await AudioTags.lyrics(path: t.path)?.replacing("\n", with: " / ") ?? "none", "| plays", player.nowPlaying?.isPlaying ?? false)
            player.stop()
        }
    }

    /// Sends what the keys on a keyboard send. macOS passes it to whatever it thinks is playing, so this first makes sure that it is this player.
    @Test(.enabled(if: folder("AUDIO_DIR") != nil)) func mediaKeysWork() async throws {
        let studio = try Studio(), player = LocalPlayer(), keys = SystemNowPlaying(), volume = player.volume!
        defer { player.stop(); player.setVolume(volume) }
        player.setVolume(0)
        let names = ["Media Keys \(UUID())", "Next"]
        player.play(try names.map { try studio.tone("\($0).wav", seconds: 30) }, startAt: 0, shuffled: .off)
        try await Task.sleep(for: .seconds(1))
        let reader = Process(), pipe = Pipe()
        reader.executableURL = URL(filePath: "/usr/bin/osascript")
        reader.arguments = ["-l", "JavaScript", URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources/nowplaying.js").standardized.path]
        reader.standardOutput = pipe
        try reader.run()
        let line = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        reader.terminate()
        try #require(line.contains(names[0]), "macOS says something else is playing")
        func wait() async throws { try await Task.sleep(for: .milliseconds(500)) }
        keys.pause(); try await wait(); #expect(player.nowPlaying?.isPlaying == false)
        keys.playPause(); try await wait(); #expect(player.nowPlaying?.isPlaying == true)
        keys.seek(to: 20); try await wait(); #expect(player.sound.currentTime > 19)
        keys.next(); try await wait(); #expect(player.nowPlaying?.title == "Next")
        keys.previous(); try await wait(); #expect(player.nowPlaying?.title == names[0])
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

    /// Prints how long the player ever stood still, and how much memory it took. Meant for thousands of large photos.
    @Test(.enabled(if: folder("PHOTOS_DIR") != nil)) func manyPhotosScrollSmoothly() async throws {
        func memory() -> Double {
            var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
            _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
            return Double(info.phys_footprint) / 1_000_000
        }
        let begin = ContinuousClock.now, files = try #require(FileLibrary.scan(folder("PHOTOS_DIR")!, for: FileKind.photos.extensions))
        print("PHOTOS", files.count, "found in", ContinuousClock.now - begin)
        let model = PlayerModel(), panel = DevicePanel(model: model)
        model.media.photos.show(files)
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(500))
        let before = memory()
        var most = before
        func measure(_ name: String, seconds: Double, _ step: (Double) -> Void) async throws {
            var gaps: [Double] = [], last = ProcessInfo.processInfo.systemUptime
            let start = last
            while last - start < seconds {
                step(last - start)
                try await Task.sleep(for: .milliseconds(8))
                let now = ProcessInfo.processInfo.systemUptime
                gaps.append((now - last) * 1000); last = now
            }
            most = max(most, memory())
            gaps.sort()
            print("PHOTOS \(name): at photo \(model.path.selected), usually \(Int(gaps[gaps.count / 2])) ms, 99% under \(Int(gaps[gaps.count * 99 / 100])) ms, longest \(Int(gaps.last!)) ms, memory \(Int(memory() - before)) MB more")
        }
        var steps = 0.0
        /// Turns at a steady rate.
        func turn(_ time: Double, _ rate: Double, _ sign: Int) { while steps < time * rate { steps += 1; model.spin(sign, at: ProcessInfo.processInfo.systemUptime) } }
        model.open(.media(.album(nil)))
        try await measure("resting", seconds: 1) { _ in }
        steps = 0; try await measure("line by line", seconds: 4) { turn($0, 20, 1) }
        steps = 0; try await measure("spinning", seconds: 4) { turn($0, 60, 1) }
        steps = 0; try await measure("spinning back", seconds: 4) { turn($0, 60, -1) }
        model.press(.select)
        steps = 0; try await measure("one by one", seconds: 4) { turn($0, 8, 1) }
        model.move(to: model.count / 2)
        let photo = try #require(model.photo), turned = ContinuousClock.now
        try await wait { model.media.large.ready(photo) != nil }
        print("PHOTOS sharp after", ContinuousClock.now - turned)
        #expect(most - before < 150)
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
    func silentSong(in folder: URL, seconds: Int = 213) throws -> Track {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
        let song = folder.appending(path: "song.wav")
        let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000)!
        silence.frameLength = 8000
        let file = try AVAudioFile(forWriting: song, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
        for _ in 0..<seconds { try file.write(from: silence) }
        try drawCover(sky: [.orange, .pink, .indigo], sun: .yellow, sea: .indigo, in: folder)
        return Track(path: song.path, modified: 0, title: "Harbour Lights", artist: "Mara Quill", album: "Low Tide", number: 1, duration: Double(seconds))
    }

    fileprivate func drawCover(sky: [Color], sun: Color, sea: Color, in folder: URL) throws {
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
        let model = spotify.model(music: AppleMusicApp(bundleID: "com.apple.finder", playlists: lists)), before = (model.choice, model.typeface, model.files.shuffle, model.files.repeatMode, model.files.volume!, model.player, model.colors)
        let temporary = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        defer {
            model.files.stop()
            (model.choice, model.typeface, model.files.shuffle, model.files.repeatMode) = (before.0, before.1, before.2, before.3)
            model.files.setVolume(before.4)
            (model.player, model.colors) = (before.5, before.6)
            try? FileManager.default.removeItem(at: temporary)
        }
        model.typeface = ProcessInfo.processInfo.environment["FONT"].flatMap(Typeface.init) ?? .chicago
        model.player = .named(ProcessInfo.processInfo.environment["PLAYER"])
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
            Track(path: temporary.appending(path: "\(n.2)/\(i).mp3").path, modified: 0, title: n.0, artist: n.1, album: n.2, number: i + 2, duration: 200,
                  genre: ["Folk", "Electronic", "Pop"][i % 3], composer: i < 5 ? "Mara Quill" : "")
        })
        var count = 0
        /// With a desktop color, the player is pictured in front of a plain window of that color.
        func shot(_ name: String, on desktop: NSColor? = nil) async throws {
            count += 1
            if let only = ProcessInfo.processInfo.environment["ONLY"], !name.contains(only) { return }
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
            // Lets go of the screen too, because a video shows in only one window.
            defer { window.orderOut(nil); window.contentView = nil; backdrop.orderOut(nil) }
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
        model.open(.browse(.coverFlow))
        try await shot("cover-flow-first")
        model.move(to: 2)
        try await shot("cover-flow")
        model.press(.next); model.press(.select); model.turn(1)
        try await shot("cover-flow-turned")
        model.press(.menu); model.press(.menu)
        try await screen(.browse(.genres), row: 1, "genres")
        try await screen(.browse(.artists(Part(genre: "Folk"))), row: 1, "genre")
        try await screen(.browse(.albums(Part(composer: "Mara Quill"))), row: 1, "composer")
        try await screen(.browse(.compilations), "compilations-none")
        try await screen(.browse(.musicMenu), row: 99, "music-menu-choices")
        try await screen(.browse(.onTheGo), "on-the-go-empty")
        model.onTheGo.add(Array(model.library.songs.prefix(3)))
        try await screen(.browse(.onTheGo), row: 3, "on-the-go")
        model.open(.browse(.onTheGo)); model.move(to: 99); model.press(.select)
        try await shot("on-the-go-clear")
        model.press(.menu); model.press(.menu)
        model.open(.songs); model.move(to: 2); #expect(model.hold(.select)); model.turn(1)
        try await shot("hold-centre")
        model.press(.menu); model.press(.menu)
        model.openSearch()
        try await shot("search-empty")
        model.search.add("lo"); model.turn(9)
        try await shot("search-typing")
        model.press(.menu)
        try await shot("search-results")
        model.press(.menu)
        model.openSearch(); model.search.add("zzz")
        try await shot("search-nothing")
        model.press(.menu); model.press(.menu)
        try await screen(.appleMusic, "apple-music")
        try await screen(.spotify, "spotify")
        try await screen(.source, "source")
        battery(15, "Battery Power")
        try await screen(.settings, row: 1, "settings")
        battery(80, "AC Power", charging: true)
        try await screen(.settings, row: 99, "settings-end")
        if model.player.isTall {
            for group in SettingsGroup.allCases { try await screen(.settingsGroup(group), "settings-\(group)") }
            let hadPanel = model.previewPanel
            model.previewPanel = false
            try await shot("main-without-panel")
            model.previewPanel = hadPanel
        }
        battery(100, "AC Power")
        try await screen(.mainMenu, row: 1, "main-menu-choices")
        try await screen(.about, "about")
        battery(80, "Battery Power")
        try await screen(.color, row: 1, "color")
        try await screen(.player, "player")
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
        try await mediaPictures(of: model, shot)
        model.open(.nowPlaying)
        model.turn(1)
        try await shot("playing-volume")
        model.press(.select); model.turn(4)
        try await shot("playing-moving-through-song")
        model.press(.select); model.turn(1)
        try await shot("playing-shuffle")
        model.turn(1)
        try await shot("playing-shuffle-albums")
        if model.player.isTall { model.press(.menu); #expect(model.hold(.select)); try await shot("playing-hold-centre") }
        model.press(.menu); model.press(.menu)
        try await soundPictures(of: model, shot)
        model.isLocked = true
        try await shot("main-with-cover-on-hold")
        model.isLocked = false
        model.library.show((0..<520).map { Track(path: "\($0)", modified: 0, title: "\(Character(UnicodeScalar(65 + $0 / 20)!)) song \($0)", artist: "Mara Quill", album: "", number: 0, duration: 1) })
        model.open(.songs)
        for i in 0...40 { model.spin(1, at: Double(i) / 48) }
        try await shot("letter")
        model.press(.menu)
        for color in model.player.colors {
            model.color = color
            try await shot("\(color.id)-on-light", on: NSColor(white: 0.93, alpha: 1))
            try await shot("\(color.id)-on-dark", on: NSColor(white: 0.09, alpha: 1))
        }
        model.colors = [:]
        model.show("A music folder isn't available. Reconnect its drive, or add it again in Settings.")
        try await shot("message")
        model.open(.albums); #expect(model.hold(.select)); model.press(.select)
        try await shot("message-added")
    }
}

extension PlayerModel {
    /// Highlights a row of Settings, in whichever of its menus this player has it.
    fileprivate func openSettings(at title: String) {
        open(.settings)
        if player.isTall, let group = SettingsGroup.allCases.first(where: { settingsRows($0).contains { $0.title == title } }) { open(.settingsGroup(group)) }
        move(to: rows.firstIndex { $0.title == title }!)
    }
}

extension ManualChecks {
    /// The equalizer, the volume limit and so on. A song from a file is loaded.
    private func soundPictures(of model: PlayerModel, _ shot: (String, NSColor?) async throws -> Void) async throws {
        let keys = ["equalizer", "volumeLimit", "ratings", "soundCheck", "bookPlaces", "bookSpeed"], before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        model.files.equalizer = .rock
        model.files.volumeLimit = 100
        model.openSettings(at: "Volume Limit")
        try await shot("sound-settings", nil)
        model.rows.first { $0.title == "EQ" }!.action()
        try await shot("sound-equalizer", nil)
        model.press(.menu); model.openSettings(at: "Clicker")
        try await shot("sound-settings-more", nil)
        model.open(.volumeLimit); model.turn(5)
        try await shot("sound-volume-limit", nil)
        model.press(.select)
        try await shot("sound-volume-limit-set", nil)
        model.turn(-9)
        try await shot("sound-volume-limit-change", nil)
        _ = model.hold(.menu)
        model.open(.nowPlaying); model.turn(-3)
        try await shot("sound-volume-with-limit", nil)
        _ = model.hold(.menu)
        model.files.volumeLimit = 100
        model.files.equalizer = .off
        model.files.rating = 0
        model.open(.nowPlaying)
        while model.bar != .rating { model.press(.select) }
        try await shot("sound-rating-none", nil)
        for _ in 0..<4 { model.turn(1) }
        try await shot("sound-rating", nil)
        model.press(.menu)
        try await shot("sound-rated", nil)
        // Not a real song.
        let verse = "Harbour lights are burning low\nAnd the tide is on its way\nEvery boat that has to go\nLeaves before the break of day\n\n"
        for (name, words) in [("lyrics", String(repeating: verse, count: 5)), ("lyrics-short", "Dəniz bu gün sakitdir,\nGəmi uzaqda görünür")] {
            try await Task.sleep(for: .milliseconds(200))  // it first finds out that the song has none
            model.lyrics.show(words)
            while model.bar != .lyrics { model.press(.select) }
            try await shot("sound-\(name)", nil)
            for _ in 0..<9 { model.turn(1) }
            try await shot("sound-\(name)-scrolled", nil)
            model.press(.menu)
        }
        _ = model.hold(.menu)

        let music = model.library.songs
        defer { model.library.show(music) }
        model.open(.audiobooks)
        try await shot("sound-books-none", nil)
        let book = AudiobookTests.book
        model.library.show(music + [book] + ["A Map of Small Islands", "Gəmilər və limanlar", "Night Ferry", "Twenty Letters to a Lighthouse Keeper"].map {
            Track(path: "/\($0).m4b", modified: 0, title: $0, artist: "Mara Quill", album: $0, number: 0, duration: 30_000)
        })
        _ = model.hold(.menu); model.open(.music); model.move(to: model.rows.firstIndex { $0.title == "Audiobooks" }!)
        try await shot("sound-books-in-menu", nil)
        model.press(.select); model.move(to: 3)
        try await shot("sound-books", nil)
        await model.files.chapterList.load(book)
        model.files.bookPlaces = [book.key: 17]; model.files.bookSpeed = .faster
        model.open(.audiobook(book))
        try await shot("sound-book-chapters", nil)
        model.press(.select)  // Resume
        model.files.pause()
        try await shot("sound-book-playing", nil)
        _ = model.hold(.menu); model.bookSpeedRow.action()
        try await shot("sound-book-speed", nil)
        _ = model.hold(.menu)
    }
}

extension ManualChecks {
    /// Sixty-four photos in the folder Pictures.
    fileprivate func drawPhotos(in box: Box) throws {
        let skies: [[Color]] = [[.orange, .pink, .indigo], [.cyan, .blue], [.black, .indigo, .green], [.white, .gray], [.purple, .orange], [.mint, .teal], [.yellow, .orange]]
        for i in 0..<64 {
            let folder = ["Harbour", "Harbour", "Lofoten 2024", "Snow", ""][i % 5], wide = i % 7 != 3
            let picture = ImageRenderer(content: ZStack {
                LinearGradient(colors: skies[i % skies.count], startPoint: .top, endPoint: .bottom)
                Circle().fill([Color.yellow, .white, .red, .mint][i % 4]).frame(width: 60).offset(x: Double(i * 37 % 160) - 80, y: Double(i * 23 % 60) - 40)
                Rectangle().fill([Color.indigo, .teal, .black, .brown][i % 4]).frame(height: 70).offset(y: wide ? 80 : 120)
            }.frame(width: wide ? 330 : 220, height: wide ? 220 : 330))
            picture.scale = 3
            try box.file("Pictures/\(folder)/IMG_\(1000 + i).jpg", NSBitmapImageRep(cgImage: picture.cgImage!).representation(using: .jpeg, properties: [:])!)
        }
    }

    /// Videos, photos, notes and the settings of the screen, with files made here. A song from a file is loaded.
    private func mediaPictures(of model: PlayerModel, _ shot: (String, NSColor?) async throws -> Void) async throws {
        let box = try Box(keeping: "videosFolder", "photosFolder", "notesFolder", "brightness", "backlight", "fitToScreen", "slideTime", "slideMusic", "slideTransition", "slideRepeat", "slideShuffle")
        defer { _ = model.hold(.menu); model.backlight.brightness = 100 }
        func home() { if model.path.screen != .main { _ = model.hold(.menu) } }
        func open(_ screens: Media...) { home(); for screen in screens { model.open(.media(screen)) } }
        func choose(_ title: String) throws { model.move(to: try #require(model.rows.firstIndex { $0.title == title }, "\(title)")); model.press(.select) }

        for (name, screen) in [("videos", Media.videos([])), ("photos", .photos)] {
            open(screen)
            try await shot("media-\(name)-none", nil)
        }
        for name in ["Festival/Friday Night.mp4", "Festival/Saturday.mp4", "Dog on the Beach.mp4", "Ferry to the Islands.mp4"] {
            try await box.film("Films/\(name)", seconds: name.contains("Dog") ? 90 : 1, color: NSColor(red: 0.1, green: 0.45, blue: 0.6, alpha: 1), width: 640, height: 360, rate: 10)
        }
        try drawPhotos(in: box)
        try await box.film("Pictures/Snow/IMG_0999.mp4", seconds: 1)
        model.media.videos.pick(box.url.appending(path: "Films"))
        model.media.photos.pick(box.url.appending(path: "Pictures"))
        try await wait { !model.media.videos.isScanning && !model.media.photos.isScanning }

        open(.videos([]))
        try await shot("media-videos", nil)
        try choose("Festival")
        try await shot("media-videos-folder", nil)
        open(.videos([]), .videoSettings)
        try await shot("media-video-settings", nil)
        open(.videos([])); try choose("Dog on the Beach")
        try await Task.sleep(for: .milliseconds(500))
        try await shot("media-video", nil)
        model.media.video.fitsToScreen = true
        model.files.volumeLimit = 80; model.turn(1)
        try await shot("media-video-fills-with-volume", nil)
        model.files.volumeLimit = 100
        model.press(.select); model.turn(6)
        try await shot("media-video-position", nil)
        model.press(.select); model.turn(-8)
        try await shot("media-video-brightness", nil)
        model.backlight.brightness = 100
        model.press(.select); model.press(.playPause)
        try await shot("media-video-paused", nil)

        open(.photos)
        try await shot("media-photos", nil)
        open(.photos, .photoSettings)
        try await shot("media-photo-settings", nil)
        open(.photos, .photoSettings, .slideTime)
        try await shot("media-slide-time", nil)
        open(.photos, .photoSettings, .slideMusic)
        try await shot("media-slide-music", nil)
        open(.photos, .photoSettings, .transitions)
        try await shot("media-slide-transitions", nil)
        open(.photos, .album(nil)); model.move(to: 7)
        try await shot("media-thumbnails", nil)
        model.move(to: 64)
        try await shot("media-thumbnails-end", nil)
        open(.photos, .album("Snow"))
        try await shot("media-thumbnails-album-with-video", nil)
        model.press(.select)
        try await shot("media-photo-video", nil)
        model.turn(2)
        try await shot("media-photo", nil)
        let upright = try #require(model.album?.photos.firstIndex { $0.name == "IMG_1003" })
        model.move(to: upright)
        try await shot("media-photo-upright", nil)
        model.press(.select); model.turn(1)
        try await shot("media-slideshow-volume", nil)
        model.press(.playPause); model.press(.select)
        try await shot("media-slideshow-paused-brightness", nil)

        open(.notes([]))
        try await shot("media-notes-none", nil)
        let list = "Packing for the islands\n\n- Wool socks, two pairs\n- The blue raincoat, and the small umbrella that still works\n- Tickets for the ferry at 7:40\n\n"
        try box.file("Notes/Packing.txt", Data(String(repeating: list, count: 4).utf8))
        try box.file("Notes/Gəmilər.txt", Data("Ağ gəmi sabah səhər limandan çıxır.\n\nBiletlər çantadadır.".utf8))
        try box.file("Notes/Recipes/Soup.txt")
        model.media.notes.pick(box.url.appending(path: "Notes"))
        try await wait { !model.media.notes.isScanning }
        try await shot("media-notes", nil)
        for name in ["Packing", "Gəmilər"] {
            open(.notes([])); try choose(name)
            try await wait { !model.media.note.lines.isEmpty }
            if name == "Packing" { model.turn(3) }
            try await shot("media-note-\(name)", nil)
        }
        open(.notes(["Recipes"])); try choose("Soup")
        try await shot("media-note-empty", nil)

        home()
        try await shot("media-main", nil)
        if model.player.isTall { model.move(to: model.rows.firstIndex { $0.title == "Photos" }!); try await shot("media-main-photos", nil); model.move(to: 0) }
        model.openSettings(at: "Brightness")
        try await shot("media-settings", nil)
        open(.brightness)
        try await shot("media-brightness", nil)
        model.turn(-20)
        try await shot("media-brightness-lowest", nil)
        model.backlight.brightness = 100
        open(.backlight); model.move(to: 6)
        try await shot("media-backlight", nil)
        home()
        model.switchOff()
        try await shot("media-off", nil)
        model.isLocked = true; model.press(.select)
        try await shot("media-off-on-hold", nil)
        model.isLocked = false; model.press(.select)
        // The message would lie over the pictures that follow.
        while model.message != nil { try await Task.sleep(for: .milliseconds(100)) }
    }
}

/// Remakes the pictures and the silent videos in the README, with silent songs. The player is on the screen for about 100 seconds meanwhile.
/// For one of them, add its name to the filter, as in ReadmePictures/photo:
///
///     mkdir -p /tmp/readme && cd /tmp/readme && node ~/ipod/docs/video/art.mjs   # real album covers and photos. Without them it draws some
///     README_DIR=/tmp/readme ~/ipod/scripts/test.sh --filter ReadmePictures
///     magick photo.png -resize 1300x -quality 88 jogwheel.webp
///     for f in short tall tall-side; do magick $f.png -resize '1700x>' -quality 88 $f.webp; done
///     for f in screen-*.png; do magick $f -quality 88 ${f%.png}.webp; done
///     npm install playwright && npx playwright install chromium && node ~/ipod/docs/video/video.mjs   # jogwheel.mp4
///     ffmpeg -i video.mp4 -vf "fps=20,scale=460:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" jogwheel.gif
///
/// Then move the .webp files and jogwheel.gif to docs/images. GitHub only plays videos that were attached to a pull request or an issue, so
/// attach the other one with `gh pr create --attach jogwheel.mp4` (at most 10 MB), and put the address it gets in the README.
@Suite(.serialized, .enabled(if: folder("README_DIR") != nil)) struct ReadmePictures {
    /// The dot that shows where the wheel is touched.
    @Observable final class Finger {
        var place = CGPoint.zero
        var isDown = false
    }

    final class Recording: NSObject, SCRecordingOutputDelegate {
        nonisolated let finished = AsyncStream<Void>.makeStream()
        nonisolated func recordingOutputDidFinishRecording(_ output: SCRecordingOutput) { finished.continuation.finish() }
        nonisolated func recordingOutput(_ output: SCRecordingOutput, didFailWithError error: any Error) { finished.continuation.finish() }
    }

    struct Album: Decodable {
        struct Song: Decodable { let title: String; let seconds: Int }
        let name: String, artist: String, songs: [Song]
    }
    private struct Art: Decodable { let albums: [Album] }

    /// What docs/video/art.mjs downloaded.
    static let art = folder("README_DIR")?.appending(path: "art")
    static let albums: [Album] = (try? art.map { try JSONDecoder().decode(Art.self, from: Data(contentsOf: $0.appending(path: "art.json"))).albums }) ?? drawn.map { album in
        Album(name: album.name, artist: album.artist, songs: [.init(title: album.song, seconds: 213)] + (2...9).map { .init(title: "Track \($0)", seconds: 200) })
    }
    /// The one that the video turns around and plays.
    static let star = albums[min(6, albums.count - 3)]

    private static let drawn: [(name: String, artist: String, song: String, sky: [Color], sun: Color, sea: Color)] = [
        ("After the Rain", "Lena Voss", "Puddles", [.mint, .teal], .white, .blue), ("City Lamps", "The Pilots", "Last Tram", [.black, .indigo, .purple], .orange, .black),
        ("Low Tide", "Mara Quill", "Harbour Lights", [.orange, .pink, .indigo], .yellow, .indigo), ("North", "The Pilots", "Fog Signal", [.black, .indigo, .green], .mint, .black),
        ("Paper Boats", "Lena Voss", "Downstream", [.yellow, .orange], .red, .brown), ("Salt", "Mara Quill", "Drift", [.white, .gray], .red, .black),
        ("Xəzər", "Dəniz", "Ağ gəmi", [.cyan, .blue], .white, .teal)]

    /// Every album has one real, silent song and a few that are only listed.
    private func library(in folder: URL) throws -> [Track] {
        try Self.albums.enumerated().flatMap { i, album in
            let place = folder.appending(path: album.name), picture = Self.art?.appending(path: "covers/\(i).png")
            let first = try ManualChecks().silentSong(in: place, seconds: album.songs[0].seconds), cover = place.appending(path: "cover.png")
            if let picture, FileManager.default.fileExists(atPath: picture.path) {
                try FileManager.default.removeItem(at: cover)
                try FileManager.default.copyItem(at: picture, to: cover)
            } else {
                try ManualChecks().drawCover(sky: Self.drawn[i].sky, sun: Self.drawn[i].sun, sea: Self.drawn[i].sea, in: place)
            }
            return album.songs.enumerated().map { n, song in
                Track(path: n == 0 ? first.path : place.appending(path: "\(n + 1).wav").path, modified: 0, title: song.title, artist: album.artist, album: album.name, number: n + 1, duration: Double(song.seconds))
            }
        }
    }

    private func photos(in box: Box) throws -> [FoundFile] {
        var place = box.url.appending(path: "Pictures")
        if let real = Self.art?.appending(path: "photos"), FileManager.default.fileExists(atPath: real.path) { place = real } else { try ManualChecks().drawPhotos(in: box) }
        return try #require(FileLibrary.scan(place, for: FileKind.photos.extensions))
    }

    private func model(_ songs: [Track], _ color: String, loaded: Int, as player: Player = .classic) -> PlayerModel {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.player = player
        (model.choice, model.typeface, model.colors, model.mainMenu) = (.auto, .chicago, [player.id: color], MainItem.standard)
        (model.files.shuffle, model.files.repeatMode) = (.off, .off)
        model.power.battery = Battery([["Type": "InternalBattery", "Current Capacity": 80, "Max Capacity": 100, "Power Source State": "Battery Power"]])
        model.library.show(songs)
        model.files.setVolume(50)
        model.files.play(model.library.songs(on: Self.albums[loaded].name, by: nil))
        return model
    }

    /// Draws for a display twice as sharp as this one, so that what is enlarged stays sharp.
    private final class SharpWindow: NSWindow { override var backingScaleFactor: CGFloat { super.backingScaleFactor * 2 } }

    /// A plain window, because the player's own would take the keyboard from whoever is typing. `twice` shows everything twice as large.
    private func open(_ view: some View, twice: Bool = false) -> NSWindow {
        let content = NSHostingView(rootView: view), zoom = twice ? 2.0 : 1
        content.frame.size = content.fittingSize
        let size = CGSize(width: content.frame.width * zoom, height: content.frame.height * zoom), room = NSView(frame: CGRect(origin: .zero, size: size))
        room.wantsLayer = true
        room.layer!.sublayerTransform = CATransform3DMakeScale(zoom, zoom, 1)
        room.addSubview(content)
        let screen = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }!.visibleFrame
        let window = (twice ? SharpWindow.self : NSWindow.self).init(contentRect: NSRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded(), width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .floating
        window.contentView = room
        window.orderFrontRegardless()
        return window
    }

    private func camera(_ window: NSWindow) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let settings = SCStreamConfiguration()
        (settings.width, settings.height) = (Int(window.frame.width) * 2, Int(window.frame.height) * 2)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        settings.colorSpaceName = CGColorSpace.sRGB
        settings.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        let shown = try await SCShareableContent.currentProcess.windows.first { $0.windowID == CGWindowID(window.windowNumber) }
        return (SCContentFilter(desktopIndependentWindow: try #require(shown)), settings)
    }

    /// A temporary music folder, and a way to remove it and put the settings back.
    private func start() throws -> (songs: [Track], cleanUp: () -> Void) {
        let temporary = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())"), keys = ["source", "typeface", "player", "bodyColor", "mainMenu", "shuffle", "repeat", "volume"]
        let before = keys.map { UserDefaults.standard.object(forKey: $0) }
        return (try library(in: temporary), {
            for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) }
            try? FileManager.default.removeItem(at: temporary)
        })
    }

    @Test func photo() async throws {
        let (songs, cleanUp) = try start()
        defer { cleanUp() }
        let menu = model(songs, "silver", loaded: 2), list = model(songs, "black", loaded: 3), playing = model(songs, "gray", loaded: 4)
        defer { [menu, list, playing].forEach { $0.files.stop() } }
        list.open(.albums); list.move(to: 2)
        playing.files.seek(to: 74); playing.open(.nowPlaying)
        let window = open(HStack(spacing: 26) { DeviceView(model: menu); DeviceView(model: list); DeviceView(model: playing) })
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(2.5))  // covers load in the background, and the one beside the menu fades in
        let (filter, settings) = try await camera(window)
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder("README_DIR")!.appending(path: "photo.png"))
    }

    /// The Short and the Tall in all their colors, and the Tall on its side.
    @Test func models() async throws {
        let (songs, cleanUp) = try start()
        defer { cleanUp() }
        func shot(_ name: String, _ models: [PlayerModel]) async throws {
            let window = open(HStack(spacing: 24) { ForEach(models.indices, id: \.self) { DeviceView(model: models[$0]) } })
            defer { window.orderOut(nil); models.forEach { $0.files.stop() } }
            try await Task.sleep(for: .seconds(2.5))  // as in photo
            let (filter, settings) = try await camera(window)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
            try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: folder("README_DIR")!.appending(path: "\(name).png"))
        }
        for player in [Player.short, .tall] {
            try await shot(player.id, player.colors.enumerated().map { i, color in
                let model = model(songs, color.id, loaded: i % Self.albums.count, as: player)
                switch i % 3 {
                case 0: break  // the main menu
                case 1: model.files.seek(to: 50); model.open(.nowPlaying)  // some songs are short
                default: model.open(.albums); model.move(to: 2)
                }
                return model
            })
        }
        let side = model(songs, "blue", loaded: 2, as: .tall)
        side.open(.browse(.coverFlow)); side.turn(3)
        try await shot("tall-side", [side])
    }

    @Test func video() async throws {
        let (songs, cleanUp) = try start()
        defer { cleanUp() }
        let model = model(songs, "silver", loaded: 2), finger = Finger()
        defer { model.files.stop() }
        let window = open(DeviceView(model: model)
            // From a shape behind the player, or its wheel and screen would cast shadows too.
            .background { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.black).padding(.top, HoldSwitch.lip).shadow(color: .black.opacity(0.4), radius: 14, y: 8) }
            .padding(32).background(Color(hex: 0xF2B632))
            .overlay(alignment: .topLeading) { Dot(finger: finger) })
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(1))  // SwiftUI makes the wheel a moment later, and covers load in the background
        let hand = try Hand(on: window, finger)
        try await record(window, as: "video.mp4") {
            try await wait(1.2)
            try await hand.press(0, 0); try await wait(0.6)  // Music
            try await hand.turn(3, from: 40, in: 0.6); try await wait(0.3)
            try await hand.press(0, 0); try await wait(0.8)  // Albums
            #expect(model.path.screen == .albums)
            try await hand.turn(4, from: 40, in: 1.2); try await wait(0.5)
            let title = model.rows[4].title
            try await hand.press(180); try await wait(1.6)  // Play
            #expect(model.path.screen == .nowPlaying && Self.albums.first { $0.name == title }?.songs[0].title == model.nowPlaying?.title && model.nowPlaying?.isPlaying == true)
            try await hand.turn(9, from: 20, in: 1.3); try await wait(2.4)  // volume
            #expect(model.volume == 77)
            try await hand.press(0, for: 0.75); try await wait(2)  // keep Menu down to go home
            #expect(model.path.screen == .main)
        }
    }

    /// The classic in the video at the top of the README. docs/video cuts it into scenes and adds the rest.
    @Test func classicFilm() async throws {
        let (songs, cleanUp) = try start(), box = try Box(keeping: "reboundBest", "clicks")
        defer { cleanUp() }
        let model = model(songs, "silver", loaded: 2)
        defer { model.files.stop() }
        model.clicks = false
        model.media.photos.show(try photos(in: box))
        let game = startedGame(model)
        try await film(model, on: Player.classic.size, as: "classic") { hand, scene in
            scene("menu")
            try await wait(3)
            try await hand.choose("Music", in: model); try await hand.choose("Cover Flow", in: model)
            #expect(model.path.screen == .browse(.coverFlow))
            try await wait(0.6)
            scene("flow")
            try await wait(0.4)
            let star = try #require(model.rows.firstIndex { $0.title == Self.star.name })
            try await hand.turn(star + 2, from: 30, in: 2.2); try await wait(0.5)
            try await hand.turn(-2, from: 100, in: 1); try await wait(0.5)
            try await hand.press(0, 0); try await wait(1.6)
            scene("song")
            try await wait(0.3)
            try await hand.press(0, 0); try await wait(1.2)
            #expect(model.path.screen == .nowPlaying && model.nowPlaying?.isPlaying == true)
            try await hand.turn(8, from: 20, in: 1.3); try await wait(2.6)

            try await hand.home(in: model)
            try await hand.choose("Photos", in: model); try await hand.choose("All Photos", in: model)
            scene("photos")
            try await wait(0.3)
            try await hand.turn(9, from: 20, in: 1.3); try await wait(0.3)
            try await hand.press(0, 0); try await wait(0.7)
            for _ in 0..<3 { try await hand.turn(1, from: 40, in: 0.3); try await wait(0.5) }
            #expect(model.path.screen == .media(.photo(nil)))

            try await hand.home(in: model)
            for title in ["Extras", "Games", "Rebound"] { try await hand.choose(title, in: model) }
            #expect(model.path.screen == .extra(.rebound))
            try await hand.press(0, 0)
            scene("game")
            try await hand.play(game, for: 5)
            #expect(game.state == .playing && game.lives == 3)

            try await hand.home(in: model)
            try await hand.choose("Settings", in: model); try await hand.choose("Color", in: model)
            scene("color")
            for title in ["Black", "Gray", "Silver"] { try await hand.choose(title, in: model); try await wait(0.4) }
            scene("end")
        }
    }

    /// The Tall in the same video. It isn't turned here, only laid out anew: docs/video turns it.
    @Test func tallFilm() async throws {
        let (songs, cleanUp) = try start()
        defer { cleanUp() }
        let model = model(songs, "blue", loaded: 2, as: .tall)
        defer { model.files.stop() }
        model.clicks = false
        try await film(model, on: CGSize(width: 520, height: 520), as: "tall") { hand, scene in
            scene("menu")
            try await wait(0.5)
            try await hand.choose("Music", in: model); try await wait(0.2)
            try await hand.press(0, 0)  // Cover Flow
            scene("lies")
            try await wait(0.9)
            #expect(model.layout == .side)
            try await hand.turn(5, from: 30, in: 1.8); try await wait(0.4)
            try await hand.turn(-2, from: 100, in: 0.9); try await wait(1)
            scene("end")
        }
    }

    /// Films a player at twice its size, and saves when each scene starts.
    private func film(_ model: PlayerModel, on stage: CGSize, as name: String, _ script: @MainActor (Hand, _ scene: @MainActor (String) -> Void) async throws -> Void) async throws {
        let finger = Finger()
        let window = open(DeviceView(model: model).frame(width: stage.width, height: stage.height).background(Color(hex: 0xF2B632)).overlay(alignment: .topLeading) { Dot(finger: finger) }, twice: true)
        defer { window.orderOut(nil) }
        try await wait(1.5)
        let hand = try Hand(on: window, finger)
        var scenes: [String: Double] = [:]
        try await record(window, as: "\(name).mp4") {
            let begin = ContinuousClock.now
            try await script(hand) { scenes[$0] = (ContinuousClock.now - begin) / .seconds(1) }
        }
        try JSONEncoder().encode(scenes).write(to: folder("README_DIR")!.appending(path: "\(name).json"))
    }

    /// The small pictures in the README: only the player's screen, in its black frame.
    @Test func screens() async throws {
        let (songs, cleanUp) = try start(), box = try Box(keeping: "reboundBest", "clocks", "ratings")
        defer { cleanUp() }
        let model = model(songs, "black", loaded: 2)
        defer { model.files.stop() }
        model.media.photos.show(try photos(in: box))
        model.extras.clocks.zones = ["America/New_York", "Asia/Tokyo", "Europe/London", "Australia/Sydney"]
        _ = startedGame(model)
        let window = open(DeviceView(model: model))
        defer { window.orderOut(nil) }
        let (filter, settings) = try await camera(window)
        func shot(_ name: String) async throws {
            try await wait(1.2)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: settings)
            let glass = CGRect(x: 41, y: 48, width: 468, height: 356)  // see Display
            try NSBitmapImageRep(cgImage: #require(image.cropping(to: glass))).representation(using: .png, properties: [:])!.write(to: folder("README_DIR")!.appending(path: "screen-\(name).png"))
            _ = model.hold(.menu)
        }
        model.open(.music); model.open(.browse(.coverFlow)); model.turn(3)
        try await shot("cover-flow")
        model.files.rating = 4; model.files.seek(to: 74); model.open(.nowPlaying)
        try await shot("now-playing")
        model.open(.media(.photos)); model.open(.media(.album(nil))); model.move(to: 7)
        try await shot("photos")
        model.open(.extra(.clocks)); model.move(to: 4)  // the first one tells where this Mac is
        #expect(model.path.top(of: model.rows.count) > 0)
        try await shot("clocks")
        var dice = Dice(seed: 11)
        model.extras.games.solitaire = Solitaire(deck: Card.deck.shuffled(using: &dice))
        model.open(.extra(.solitaire))
        try await shot("solitaire")
        model.open(.extra(.rebound)); model.press(.select)
        try await shot("rebound")
    }

    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }

    /// A game that is paused with some bricks gone.
    private func startedGame(_ model: PlayerModel) -> Rebound {
        let game = model.extras.games.rebound
        game.press()
        for _ in 0..<1500 { game.turn(game.ball.x > game.paddle + 5 ? 1 : game.ball.x < game.paddle - 5 ? -1 : 0); game.step(0.02) }
        game.pause()
        return game
    }

    /// Films a window while `script` runs.
    private func record(_ window: NSWindow, as name: String, _ script: @MainActor () async throws -> Void) async throws {
        let (filter, settings) = try await camera(window), file = SCRecordingOutputConfiguration(), recording = Recording()
        file.outputURL = folder("README_DIR")!.appending(path: name)
        try? FileManager.default.removeItem(at: file.outputURL)
        let stream = SCStream(filter: filter, configuration: settings, delegate: nil)
        try stream.addRecordingOutput(SCRecordingOutput(configuration: file, delegate: recording))
        try await stream.startCapture()
        try await script()
        try await stream.stopCapture()
        for await _ in recording.finished.stream {}
    }

    /// Touches the wheel with real mouse events.
    private struct Hand {
        let window: NSWindow, content: NSView, finger: Finger

        init(on window: NSWindow, _ finger: Finger) throws {
            (self.window, self.finger, content) = (window, finger, try #require(window.contentView?.subviews.first))
        }

        /// The Tall gets a new one when it lies down.
        private var wheel: WheelInput.InputView {
            func find(in view: NSView) -> WheelInput.InputView? { view as? WheelInput.InputView ?? view.subviews.lazy.compactMap(find).first }
            return find(in: content)!
        }

        /// Turns to a row and presses the centre button.
        func choose(_ title: String, in model: PlayerModel) async throws {
            let rows = try #require(model.rows.firstIndex { $0.title == title }, "\(title)") - model.path.selected
            if rows != 0 { try await turn(rows, from: rows > 0 ? 40 : 140, in: 0.35 + 0.12 * Double(abs(rows))); try await Task.sleep(for: .seconds(0.35)) }
            #expect(model.rows[model.path.selected].title == title)
            try await press(0, 0); try await Task.sleep(for: .seconds(0.6))
        }

        /// Keeps Menu down.
        func home(in model: PlayerModel) async throws {
            try await press(0, for: 0.75); try await Task.sleep(for: .seconds(0.6))
            #expect(model.path.screen == .main)
        }

        /// Degrees go clockwise from the top; `reach` is a share of the wheel's radius.
        func touch(_ type: NSEvent.EventType, _ degrees: Double, _ reach: Double) {
            let wheel = wheel, a = degrees * .pi / 180, r = wheel.bounds.width / 2 * reach
            let spot = NSPoint(x: wheel.bounds.midX + sin(a) * r, y: wheel.bounds.midY - cos(a) * r), place = wheel.convert(spot, to: nil)
            finger.place = wheel.convert(spot, to: content)
            let event = NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: finger.isDown = true; wheel.mouseDown(with: event)
            case .leftMouseUp: finger.isDown = false; wheel.mouseUp(with: event)
            default: wheel.mouseDragged(with: event)
            }
        }
        func press(_ degrees: Double, _ reach: Double = 0.82, for seconds: Double = 0.16) async throws {
            touch(.leftMouseDown, degrees, reach); try await Task.sleep(for: .seconds(seconds)); touch(.leftMouseUp, degrees, reach)
        }
        func turn(_ rows: Int, from start: Double, in seconds: Double) async throws {
            let whole = Double(rows) * 15 + (rows < 0 ? -4 : 4), begin = ContinuousClock.now
            touch(.leftMouseDown, start, 0.7)
            while true {
                let share = min(1, (ContinuousClock.now - begin) / .seconds(seconds))
                touch(.leftMouseDragged, start + whole * share * share * (3 - 2 * share), 0.7)
                if share == 1 { break }
                try await Task.sleep(for: .seconds(1 / 120.0))
            }
            try await Task.sleep(for: .seconds(0.1))
            touch(.leftMouseUp, start + whole, 0.7)
        }
        /// Keeps the paddle under the ball, a little off the middle so that the ball flies toward the bricks.
        func play(_ game: Rebound, for seconds: Double) async throws {
            let begin = ContinuousClock.now, start = game.paddle
            var angle = 90.0
            touch(.leftMouseDown, angle, 0.7)
            while ContinuousClock.now - begin < .seconds(seconds) {
                let bricks = game.bricks.map { game.box(of: $0).midX }.reduce(0, +) / Double(max(1, game.bricks.count))
                let goal = 90 + (game.ball.x + (bricks < game.ball.x ? 7 : -7) - start) / Rebound.stride * 15
                angle += (goal - angle) * 0.15
                touch(.leftMouseDragged, angle, 0.7)
                try await Task.sleep(for: .seconds(1 / 60.0))
            }
            touch(.leftMouseUp, angle, 0.7)
        }
    }

    private struct Dot: View {
        let finger: Finger
        var body: some View {
            Circle().fill(.black.opacity(0.28)).strokeBorder(.white.opacity(0.9), lineWidth: 1.5).frame(width: 26, height: 26)
                .scaleEffect(finger.isDown ? 1 : 1.5).opacity(finger.isDown ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: finger.isDown)
                .position(finger.place)
        }
    }
}
