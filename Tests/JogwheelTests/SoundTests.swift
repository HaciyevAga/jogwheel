import AVFoundation
import Testing
@testable import Jogwheel

/// Makes sound files, and plays them into memory instead of the speakers, as fast as the Mac can.
final class Studio {
    let folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: folder) }

    /// A steady tone. The file's extension decides its format.
    @discardableResult func tone(_ name: String, _ hertz: Double = 440, seconds: Double = 2, loud: Double = 0.1, codec: AudioFormatID? = nil, rate: Double = 44_100, channels: AVAudioChannelCount = 2) throws -> Track {
        let url = folder.appending(path: name)
        let codec = codec ?? ["m4a": kAudioFormatMPEG4AAC, "m4b": kAudioFormatMPEG4AAC, "aac": kAudioFormatMPEG4AAC, "flac": kAudioFormatFLAC][url.pathExtension] ?? kAudioFormatLinearPCM
        var settings: [String: Any] = [AVFormatIDKey: codec, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels]
        if codec != kAudioFormatMPEG4AAC { settings[codec == kAudioFormatLinearPCM ? AVLinearPCMBitDepthKey : AVEncoderBitDepthHintKey] = 16 }
        if codec == kAudioFormatLinearPCM { settings[AVLinearPCMIsBigEndianKey] = url.pathExtension != "wav" }
        let file = try AVAudioFile(forWriting: url, settings: settings)
        let count = AVAudioFrameCount(seconds * rate), sound = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count)!
        sound.frameLength = count
        for c in 0..<Int(channels) { for i in 0..<Int(count) { sound.floatChannelData![c][i] = Float(loud * sin(2 * .pi * hertz * Double(i) / rate)) } }
        try file.write(from: sound)
        return Track(path: url.path, modified: 0, title: url.deletingPathExtension().lastPathComponent, artist: "", album: "", number: 0, duration: seconds)
    }

    func broken(_ name: String) throws -> Track {
        try Data("not a song".utf8).write(to: folder.appending(path: name))
        return Track(path: folder.appending(path: name).path, modified: 0, title: name, artist: "", album: "", number: 0, duration: 1)
    }

    static func rehearse(_ sound: SoundEngine) throws {
        try sound.engine.enableManualRenderingMode(.offline, format: AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!, maximumFrameCount: 4096)
        sound.isRehearsal = true
        sound.volume = 1
    }

    /// The next seconds of sound. Whatever happens at the end of a song has happened when it returns.
    @discardableResult static func listen(to sound: SoundEngine, for seconds: Double) async throws -> [Float] {
        let part = AVAudioPCMBuffer(pcmFormat: sound.engine.manualRenderingFormat, frameCapacity: 4096)!
        var heard: [Float] = []
        while heard.count < Int(seconds * 44_100), sound.engine.isRunning {
            #expect(try sound.engine.renderOffline(4096, to: part) == .success)
            heard += UnsafeBufferPointer(start: part.floatChannelData![0], count: Int(part.frameLength))
            try await Task.sleep(for: .milliseconds(1))
        }
        try await Task.sleep(for: .milliseconds(30))
        return heard
    }

    static func loudness(_ sound: [Float]) -> Float { (sound.reduce(0) { $0 + $1 * $1 } / Float(max(1, sound.count))).squareRoot() }
    /// Counts how often the sound swings from below to above zero.
    static func pitch(_ sound: [Float]) -> Double { Double(zip(sound, sound.dropFirst()).count { $0 < 0 && $1 >= 0 }) * 44_100 / Double(sound.count) }
}

/// Changes settings of one player only. What it saves is put back at once, because other tests run meanwhile.
func privately(_ keys: String..., change: () -> Void) {
    let before = keys.map { UserDefaults.standard.object(forKey: $0) }
    change()
    for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) }
}

/// Everything the player did when it was still an AVAudioPlayer.
@Suite(.timeLimit(.minutes(1))) struct LocalPlayerTests {
    let studio: Studio, player = LocalPlayer()
    init() throws {
        studio = try Studio()
        try Studio.rehearse(player.sound)
    }
    @discardableResult private func listen(_ seconds: Double) async throws -> [Float] { try await Studio.listen(to: player.sound, for: seconds) }
    private func set(_ repeating: RepeatMode) { privately("repeat") { player.repeatMode = repeating } }

    @Test func playsPausesAndGoesOnWhereItStopped() async throws {
        player.play([try studio.tone("a.wav", seconds: 5)], startAt: 0)
        #expect(player.nowPlaying?.isPlaying == true && player.nowPlaying?.duration == 5)
        let heard = try await listen(1)
        #expect(abs(Studio.pitch(heard) - 440) < 5 && abs(Studio.loudness(heard) - 0.0707) < 0.003)
        player.playPause()
        let place = try #require(player.nowPlaying?.elapsed)
        #expect(player.nowPlaying?.isPlaying == false && abs(place - 1) < 0.15)
        #expect(try await listen(1).isEmpty)
        player.playPause()
        #expect(abs(player.nowPlaying!.elapsed - place) < 0.01 && player.nowPlaying!.isPlaying)
        try await listen(1)
        #expect(abs(player.sound.currentTime - place - 1) < 0.15)
    }
    @Test func seeksWhilePlayingAndWhilePaused() async throws {
        player.play([try studio.tone("a.wav", seconds: 5)], startAt: 0)
        player.seek(to: 3); #expect(abs(player.nowPlaying!.elapsed - 3) < 0.01 && player.nowPlaying?.isPlaying == true)
        try await listen(0.5)
        #expect(abs(player.sound.currentTime - 3.5) < 0.15)
        player.pause()
        player.seek(to: 1); #expect(player.nowPlaying?.elapsed == 1 && player.nowPlaying?.isPlaying == false)
        player.seek(to: 99); #expect(player.nowPlaying?.elapsed == 4.5)  // never straight into the next song
        player.seek(to: -9); #expect(player.nowPlaying?.elapsed == 0)
    }
    @Test func goesOnToTheNextSongAndStopsAfterTheLast() async throws {
        player.play([try studio.tone("low.wav", 300, seconds: 1), try studio.tone("high.wav", 900, seconds: 1)], startAt: 0, shuffled: .off)
        set(.off)
        try await listen(1.2)
        #expect(player.nowPlaying?.title == "high" && player.nowPlaying?.isPlaying == true && player.nowPlaying?.sequence == "2 of 2")
        #expect(abs(Studio.pitch(try await listen(0.5)) - 900) < 10)
        try await listen(1)
        #expect(player.nowPlaying?.title == "high" && player.nowPlaying?.isPlaying == false && player.nowPlaying?.elapsed == 0)
        #expect(!player.sound.engine.isRunning)  // costs nothing once it is quiet
        player.playPause()
        #expect(player.nowPlaying?.isPlaying == true)
    }
    @Test func theNextSongStartsAtZeroWhateverItsSampleRate() async throws {
        player.play([try studio.tone("a.wav", seconds: 3), try studio.tone("b.wav", seconds: 9, rate: 22_050), try studio.tone("c.wav", seconds: 9, rate: 96_000)], startAt: 0, shuffled: .off)
        for _ in 0..<2 {
            try await listen(1)
            player.next()
            #expect(player.nowPlaying!.elapsed < 0.05)
        }
    }
    @Test func repeatsOneOrAll() async throws {
        let songs = [try studio.tone("a.wav", seconds: 0.6), try studio.tone("b.wav", seconds: 0.6)]
        player.play(songs, startAt: 1, shuffled: .off)
        set(.one); try await listen(0.8)
        #expect(player.nowPlaying?.title == "b" && player.nowPlaying?.isPlaying == true)
        set(.all); try await listen(0.6)
        #expect(player.nowPlaying?.title == "a" && player.nowPlaying?.isPlaying == true)
    }
    @Test func skipsFilesThatWontOpen() async throws {
        var problems: [String] = []
        player.onProblem = { problems.append($0) }
        set(.off)
        player.play([try studio.broken("a.mp3"), try studio.broken("b.m4a"), try studio.tone("c.wav", seconds: 0.6), try studio.broken("d.flac"), try studio.tone("e.wav")], startAt: 0, shuffled: .off)
        #expect(player.nowPlaying?.title == "c" && player.nowPlaying?.isPlaying == true && problems == ["Skipped 2 files that won't open"])
        try await listen(0.8)
        #expect(player.nowPlaying?.title == "e" && player.nowPlaying?.isPlaying == true && problems.last == "Skipped a file that won't open")
        player.play([try studio.broken("a.mp3")], startAt: 0)
        #expect(player.nowPlaying == nil && problems.last?.hasPrefix("These files won't open") == true)
    }
    @Test func nextAndPreviousKeepPlayingOrStayPaused() async throws {
        let songs = try ["a", "b", "c"].map { try studio.tone("\($0).wav", seconds: 6) }
        player.play(songs, startAt: 0, shuffled: .off)
        player.next(); #expect(player.nowPlaying?.title == "b" && player.nowPlaying?.isPlaying == true)
        player.pause()
        player.next(); #expect(player.nowPlaying?.title == "c" && player.nowPlaying?.isPlaying == false)
        player.previous(); #expect(player.nowPlaying?.title == "b" && player.nowPlaying?.isPlaying == false)
        player.seek(to: 4)
        player.previous(); #expect(player.nowPlaying?.title == "b" && player.nowPlaying?.elapsed == 0)
    }
    @Test func everyFormatPlays() async throws {
        // MP3 is missing, because macOS can't make one. AUDIO_DIR in ManualChecks covers it.
        for (name, codec, rate, channels) in [("a.wav", nil, 44_100, 2), ("a.aif", nil, 48_000, 2), ("a.aiff", nil, 44_100, 1), ("aac.m4a", nil, 44_100, 2), ("a.aac", nil, 44_100, 2),
                                              ("alac.m4a", kAudioFormatAppleLossless, 96_000, 2), ("a.flac", nil, 48_000, 1)] as [(String, AudioFormatID?, Double, AVAudioChannelCount)] {
            player.play([try studio.tone(name, seconds: 2, codec: codec, rate: rate, channels: channels)], startAt: 0)
            #expect(player.nowPlaying?.isPlaying == true, "\(name)")
            player.seek(to: 0.5)
            let heard = try await listen(1).suffix(22_050)
            #expect(abs(Studio.pitch(Array(heard)) - 440) < 8 && abs(Studio.loudness(Array(heard)) - 0.0707) < 0.005, "\(name)")
        }
    }
    @Test func songsWithDifferentSampleRatesFollowEachOther() async throws {
        let rates = [44_100.0, 96_000, 48_000, 192_000, 22_050, 88_200, 44_100]
        player.play(try rates.map { try studio.tone("\(Int($0)).wav", seconds: 1, rate: $0) }, startAt: 0, shuffled: .off)
        for rate in rates {
            #expect(player.nowPlaying?.title == "\(Int(rate))")
            let heard = Array(try await listen(0.6).suffix(11_025))
            #expect(abs(Studio.pitch(heard) - 440) < 10 && abs(Studio.loudness(heard) - 0.0707) < 0.005, "\(rate)")
            player.next()
        }
    }
    @Test func volumeIsForThisPlayerOnly() async throws {
        player.play([try studio.tone("a.wav", seconds: 5)], startAt: 0)
        privately("volume") { player.setVolume(50) }
        #expect(abs(Studio.loudness(try await listen(1).suffix(22_050)) - 0.0354) < 0.002)
    }
    /// macOS stops the engine then, and forgets how far it had played.
    @Test func anotherSoundOutputPlaysOnFromTheSamePlace() async throws {
        player.play([try studio.tone("a.wav", seconds: 5)], startAt: 0)
        try await listen(1)
        let place = player.sound.currentTime
        func changeOutput() async throws {
            player.sound.engine.stop()
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: player.sound.engine)
            try await Task.sleep(for: .milliseconds(20))
        }
        try await changeOutput()
        #expect(player.nowPlaying?.isPlaying == true && abs(player.sound.currentTime - place) < 0.2)
        #expect(Studio.loudness(try await listen(0.5)) > 0.05)
        player.pause()
        try await changeOutput()
        #expect(player.nowPlaying?.isPlaying == false && !player.sound.engine.isRunning)
        player.playPause()
        #expect(player.nowPlaying?.isPlaying == true)
    }
    @Test func unpluggedHeadphonesPause() async throws {
        let model = PlayerModel()
        try Studio.rehearse(model.files.sound)
        model.files.play([try studio.tone("a.wav", seconds: 5)], startAt: 0)
        try await Studio.listen(to: model.files.sound, for: 1)
        model.headphones.onGone()
        #expect(model.files.nowPlaying?.isPlaying == false && abs(model.files.nowPlaying!.elapsed - 1) < 0.15)
        model.press(.playPause)
        #expect(model.files.nowPlaying?.isPlaying == true)
    }
}

@Suite(.timeLimit(.minutes(1))) struct EqualizerTests {
    /// How much each preset changes a low, a middle and a high tone, in decibels. On an iPod these are the same to within 1 dB.
    @Test func presetsSoundLikeTheIPods() async throws {
        let studio = try Studio(), expected: [(Equalizer, [Float])] = [(.off, [0, 0, 0]), (.flat, [0, 0, 0]), (.bassBooster, [-0.4, -6.3, -6]), (.trebleBooster, [-6, -5.3, -0.3]),
                                                                       (.vocalBooster, [-8.3, 0, -5.6]), (.spokenWord, [-6.2, -0.3, -2.2]), (.loudness, [-1.8, -6.4, -1.7])]
        let sound = SoundEngine()
        try Studio.rehearse(sound)
        for (i, hertz) in [64.0, 1000, 8000].enumerated() {
            #expect(sound.open(URL(filePath: try studio.tone("\(hertz).wav", hertz, seconds: 9).path)))
            sound.play()
            for (preset, decibels) in expected {
                sound.equalizer = preset
                let heard = try await Studio.listen(to: sound, for: 1).suffix(22_050)
                #expect(abs(20 * log10(Studio.loudness(Array(heard)) / 0.0707) - decibels[i]) < 1, "\(preset) at \(hertz) Hz")
            }
        }
    }
    @Test func theLastPresetOpensHighlightedAndIsRemembered() throws {
        let before = UserDefaults.standard.object(forKey: "equalizer")
        defer { UserDefaults.standard.set(before, forKey: "equalizer") }
        let model = PlayerModel()
        model.files.equalizer = .off
        model.open(.settings)
        model.move(to: try #require(model.rows.firstIndex { $0.title == "EQ" }))
        model.press(.select)
        #expect(model.path.screen == .equalizer && model.rows.count == 23 && model.highlighted?.title == "Off")
        model.move(to: 17); model.press(.select)
        #expect(model.files.equalizer == .rock && model.highlighted?.title == "Rock" && model.highlighted?.detail == "✓")
        model.press(.menu)
        #expect(model.highlighted?.title == "EQ" && model.highlighted?.detail == "Rock")
        model.press(.select)
        #expect(model.highlighted?.title == "Rock")
        #expect(LocalPlayer().equalizer == .rock && LocalPlayer().sound.equalizer == .rock)
    }
}

@Suite(.timeLimit(.minutes(1))) struct VolumeLimitTests {
    /// A player with its own settings, and a way to put the shared ones back.
    private func start() -> (PlayerModel, () -> Void) {
        let keys = ["volume", "volumeLimit"], before = keys.map { UserDefaults.standard.object(forKey: $0) }, model = PlayerModel()
        privately("source") { model.choice = .files }
        model.files.volumeLimit = 100
        model.files.setVolume(50)
        return (model, { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } })
    }

    @Test func theWheelTriesAVolumeAndTheCentreButtonMakesItTheLimit() {
        let (model, putBack) = start()
        defer { putBack() }
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.open(.settings)
        model.rows.first { $0.title == "Volume Limit" }!.action()
        #expect(model.path.screen == .volumeLimit && model.files.volumeTrial == 50)  // starts at the current volume
        model.spin(4)
        #expect(model.files.volumeTrial == 62 && model.files.sound.volume == 0.62 && model.files.volumeLimit == 100 && clicks == 1)
        model.press(.select)
        #expect(model.files.volumeLimit == 62 && model.path.screen == .volumeLimit)
        model.turn(99); #expect(model.files.volumeTrial == 100 && clicks == 2)
        model.turn(1); #expect(clicks == 2)
        model.press(.menu)
        // What was only tried is forgotten, and the volume is what it was.
        #expect(model.path.screen == .settings && model.files.volumeLimit == 62 && model.volume == 50 && model.files.sound.volume == 0.5)
        #expect(model.rows.first { $0.title == "Volume Limit" }?.detail == "62%")
        #expect(LocalPlayer().volumeLimit == 62)
    }
    @Test func nothingGetsLouderThanTheLimit() {
        let (model, putBack) = start()
        defer { putBack() }
        model.files.volumeLimit = 40
        #expect(model.volume == 40 && model.files.sound.volume == 0.4)
        model.files.setVolume(90); #expect(model.volume == 40)
        model.open(.nowPlaying)
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(1); #expect(model.volume == 40 && clicks == 0 && model.bar == .volume)
        model.turn(-1); #expect(model.volume == 37 && clicks == 1)
        // All the way up is no limit again.
        model.files.volumeLimit = 100
        model.turn(1); #expect(model.volume == 40)
        model.turn(99); #expect(model.volume == 100)
    }
    @Test func goingToTheMainMenuEndsTheTrialToo() {
        let (model, putBack) = start()
        defer { putBack() }
        model.open(.settings); model.open(.volumeLimit)
        model.turn(10); #expect(model.files.sound.volume == 0.8)
        #expect(model.hold(.menu) && model.files.volumeTrial == nil && model.files.sound.volume == 0.5)
    }
}

@Suite(.timeLimit(.minutes(1))) struct SoundCheckTests {
    let studio: Studio
    init() throws { studio = try Studio() }
    private var cache: URL { studio.folder.appending(path: "loudness.json") }
    private func player(checked: Bool = true) throws -> LocalPlayer {
        let player = LocalPlayer(check: SoundCheck(cache: cache))
        try Studio.rehearse(player.sound)
        privately("soundCheck") { player.soundCheck = checked }
        return player
    }

    /// The standard says that this tone at a tenth of full level is -20 LUFS in stereo.
    @Test func measuresLikeTheStandard() async throws {
        for (name, rate, channels) in [("a.wav", 44_100, 2), ("b.flac", 48_000, 2), ("c.wav", 96_000, 2), ("d.wav", 22_050, 2), ("mono.wav", 44_100, 1)] as [(String, Double, AVAudioChannelCount)] {
            let loudness = try #require(await Loudness.of(URL(filePath: try studio.tone(name, 997, rate: rate, channels: channels).path)))
            #expect(abs(loudness + 20) < 0.1, "\(name): \(loudness)")
        }
        #expect(await Loudness.of(URL(filePath: try studio.tone("silence.wav", loud: 0).path)) == nil)
        #expect(await Loudness.of(URL(filePath: try studio.broken("broken.mp3").path)) == nil)
    }
    @Test func silentAndQuietPartsDontCount() throws {
        let loud = [Double](repeating: 0.01, count: 100), quiet = [Double](repeating: 0.0001, count: 100), silent = [Double](repeating: 0, count: 100)
        let alone = try #require(Loudness.loudness(of: loud))
        #expect(abs(alone + 20.69) < 0.01)
        #expect(abs(Loudness.loudness(of: loud + quiet + silent)! - alone) < 0.2)
        #expect(Loudness.loudness(of: silent) == nil && Loudness.loudness(of: []) == nil && Loudness.loudness(of: [0.01]) != nil)
    }
    @Test func songsEndUpEquallyLoud() async throws {
        let songs = [try studio.tone("quiet.wav", 997, seconds: 4, loud: 0.03), try studio.tone("loud.wav", 997, seconds: 4, loud: 0.9), try studio.tone("mono.flac", 997, seconds: 4, loud: 0.2, channels: 1),
                     try studio.tone("fine.m4a", 997, seconds: 4, loud: 0.4, rate: 48_000)]
        for round in ["measured while it plays", "remembered"] {
            let player = try player()
            player.play(songs, startAt: 0, shuffled: .off)
            for song in songs {
                #expect(player.nowPlaying?.title == song.title)
                if round != "remembered" { try await Task.sleep(for: .milliseconds(300)) }
                // -16 LUFS is this loud for this tone.
                let heard = 20 * log10(Studio.loudness(Array(try await Studio.listen(to: player.sound, for: 0.8).suffix(8_820))) / 0.0707) - 20
                #expect(abs(heard + 16) < 0.3, "\(song.title) \(round): \(heard)")
                player.next()
            }
            player.stop()
        }
        // Without it, they are as different as they were.
        let player = try player(checked: false)
        player.play(songs, startAt: 0, shuffled: .off)
        #expect(abs(Studio.loudness(Array(try await Studio.listen(to: player.sound, for: 0.8).suffix(8_820))) - 0.03 * 0.7071) < 0.001)
    }
    /// A quiet song with loud moments. Making it 15 dB louder would push those far over the top.
    @Test func louderNeverMeansDistorted() async throws {
        let sound = SoundEngine()
        try Studio.rehearse(sound)
        #expect(sound.open(URL(filePath: try studio.tone("peaks.wav", loud: 0.9).path)))
        sound.gain = 15
        sound.play()
        let peak = try await Studio.listen(to: sound, for: 1).map(abs).max()!
        #expect(peak > 0.7 && peak <= 1)
    }
    @Test func aChangedFileIsMeasuredAgain() async throws {
        let check = SoundCheck(cache: cache)
        var song = try studio.tone("a.wav", 997)
        await check.measure(song)
        #expect(abs(try #require(check.gain(for: song)) - 4) < 0.1)
        #expect(SoundCheck(cache: cache).gain(for: song) == check.gain(for: song))
        try studio.tone("a.wav", 997, loud: 0.05)
        song.modified = 1
        #expect(check.gain(for: song) == nil)
        await check.measure(song)
        #expect(abs(try #require(check.gain(for: song)) - 10) < 0.1)
    }
}

@Suite struct RatingTests {
    private func song(_ path: String) -> Track { Track(path: path, modified: 0, title: "", artist: "", album: "", number: 0, duration: 1) }

    @Test func theCentreButtonLeadsToTheStarsAndTheWheelSetsThem() async throws {
        let before = UserDefaults.standard.object(forKey: "ratings"), studio = try Studio(), model = PlayerModel()
        defer { UserDefaults.standard.set(before, forKey: "ratings") }
        try Studio.rehearse(model.files.sound)
        privately("source") { model.choice = .files }
        model.files.ratings = [:]
        model.files.play([try studio.tone("a.wav"), try studio.tone("b.wav")], startAt: 0, shuffled: .off)
        model.open(.nowPlaying)
        let bars = (0..<4).map { _ in model.press(.select); return model.bar }
        #expect(bars == [.position, .shuffle, .rating, .progress])  // the guide's order
        for _ in 0..<3 { model.press(.select) }
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(-1); #expect(model.files.rating == 0 && clicks == 0)
        for _ in 0..<7 { model.turn(1) }
        #expect(model.files.rating == 5 && clicks == 5)
        model.turn(-1); #expect(model.files.rating == 4)
        model.press(.menu); #expect(model.bar == .progress && model.path.screen == .nowPlaying)
        model.files.next(); #expect(model.files.rating == 0)  // another song
        model.files.previous()
        #expect(model.files.rating == 4 && LocalPlayer().ratings == model.files.ratings && model.files.ratings.count == 1)
        model.files.rating = 0; #expect(model.files.ratings.isEmpty)
    }
    @Test func ratingsSurviveMovingTheMusicFolder() {
        #expect(song("/Volumes/Music/Mara Quill/Low Tide/01.mp3").key == song("/Users/me/Songs/Mara Quill/Low Tide/01.mp3").key)
        #expect(song("/Music/Mara Quill/Low Tide/01.mp3").key != song("/Music/Mara Quill/Salt/01.mp3").key)
        #expect(song("/a.mp3").key == "a.mp3")
    }
    @Test func withoutASongThereIsNothingToRate() {
        let model = PlayerModel(), before = model.choice
        defer { model.choice = before }
        model.choice = .files
        model.files.rating = 3
        #expect(model.files.rating == 0)
    }
}

@Suite(.timeLimit(.minutes(1))) struct LyricsTests {
    /// The block of texts in a FLAC file.
    private func texts(_ entries: [String]) -> Data {
        func size(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
        return entries.reduce(size(4) + Data("test".utf8) + size(entries.count)) { $0 + size($1.utf8.count) + Data($1.utf8) }
    }
    private func flac(_ entries: [String]) -> Data {
        let block = texts(entries)
        // Something else comes first, as in real files.
        return Data("fLaC".utf8) + [0, 0, 0, 34] + Data(count: 34) + [0x84, UInt8(block.count >> 16), UInt8(block.count >> 8 & 255), UInt8(block.count & 255)] + block
    }

    @Test func readsTheTextInFLACFiles() async throws {
        let studio = try Studio(), file = studio.folder.appending(path: "a.flac")
        try flac(["TITLE=Compass", "Lyrics=Gəmi uzaqda\nx = y"]).write(to: file)
        #expect(await AudioTags.lyrics(path: file.path) == "Gəmi uzaqda\nx = y")
        try flac(["TITLE=Compass"]).write(to: file)
        #expect(await AudioTags.lyrics(path: file.path) == nil)
    }
    @Test func brokenFLACFilesAreHarmless() async throws {
        let whole = flac(["LYRICS=la la la"]), studio = try Studio(), file = studio.folder.appending(path: "a.flac")
        for length in 0..<whole.count {
            try whole.prefix(length).write(to: file)
            #expect(await AudioTags.lyrics(path: file.path) == nil)
        }
        #expect(AudioTags.flacLyrics(Data(repeating: 0xFF, count: 64)) == nil)
    }
    @Test func timesAndOddLineEndsAreRemoved() {
        #expect(AudioTags.tidyLyrics("[00:12.34]One\r\n[00:15.00][01:15.00] Two\rThree [live]\n") == "One\nTwo\nThree [live]")
        #expect(AudioTags.tidyLyrics(" \n") == nil)
    }
    @Test func theWheelScrollsThemUntilTheEnd() async throws {
        let studio = try Studio(), file = studio.folder.appending(path: "a.flac"), model = PlayerModel()
        try Studio.rehearse(model.files.sound)
        privately("source") { model.choice = .files }
        // The sound comes from one file and the lyrics from another, because macOS can't write any.
        model.files.play([try studio.tone("b.wav"), try studio.tone("c.wav")], startAt: 0, shuffled: .off)
        try flac(["LYRICS=la\nla"]).write(to: file)
        try await Task.sleep(for: .milliseconds(50))
        model.open(.nowPlaying)
        for _ in 0..<3 { model.press(.select) }
        #expect(model.bar == .rating)
        model.press(.select); #expect(model.bar == .progress)  // no lyrics, no such step
        model.lyrics.load(file.path) {}
        while model.lyrics.text == nil { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<4 { model.press(.select) }
        #expect(model.bar == .lyrics && model.lyrics.text == "la\nla")
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.lyrics.height = 50; model.turn(1); #expect(model.lyrics.top == 0 && clicks == 0)  // all of it is on the screen
        model.lyrics.height = 283
        model.turn(1); #expect(model.lyrics.top == model.lyrics.line && clicks == 1)
        model.turn(99); #expect(abs(model.lyrics.top - 10 * 14.15) < 0.01)  // 20 lines, of which 10 fit
        model.turn(-99); #expect(model.lyrics.top == 0)
        // The next song has none.
        model.files.next()
        try await wait { model.bar == .progress }  // a slow Mac takes a moment to look
        #expect(model.bar == .progress && model.lyrics.text == nil)
    }
}

@Suite(.timeLimit(.minutes(1))) struct AudiobookTests {
    /// 40 seconds in three chapters, which start at 0, 10 and 25 and sound like 300, 500 and 800 hertz.
    static let book = AudioTags.track(at: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Files/book.m4b"), modified: 0)!
    let book = Self.book, studio: Studio, model = PlayerModel()
    var player: LocalPlayer { model.files }

    init() throws {
        studio = try Studio()
        try Studio.rehearse(model.files.sound)
        let player = model.files
        privately("source") { [model] in model.choice = .files }
        privately("bookPlaces", "bookSpeed", "repeat", "shuffle") { (player.bookPlaces, player.bookSpeed, player.repeatMode, player.shuffle) = ([:], .normal, .off, .off) }
    }
    /// Plays the book, and waits until its chapters are known.
    private func start(from place: Double? = nil) async throws {
        player.play([book], from: place)
        while player.nowPlaying?.sequence == "" { try await Task.sleep(for: .milliseconds(5)) }
    }
    @discardableResult private func listen(_ seconds: Double) async throws -> [Float] { try await Studio.listen(to: player.sound, for: seconds) }

    @Test func readsTheChapters() async throws {
        let chapters = await AudioTags.chapters(path: book.path)
        #expect(book.title == "The Lighthouse" && chapters.map(\.title) == ["Opening", "Gəmi uzaqda", "The Last Lamp"])
        #expect(zip(chapters, [0, 10, 25]).allSatisfy { abs($0.start - $1) < 0.1 })
        #expect(await AudioTags.chapters(path: try studio.tone("a.m4b").path).isEmpty)
        #expect(await AudioTags.chapters(path: "/nowhere.m4b").isEmpty)
    }
    @Test func booksStayOutOfTheMusic() throws {
        model.library.show([book]); #expect(!model.library.isEmpty && model.library.songs.isEmpty)
        let song = try studio.tone("song.wav")
        model.library.show([book, song])
        #expect(model.library.songs == [song] && model.library.books == [book] && model.library.albums.flatMap(\.songs) == [song] && model.library.artists.count == 1)
    }
    @Test func theLibraryRemembersThem() async throws {
        let cache = studio.folder.appending(path: "library.json"), library = MusicLibrary(cache: cache)
        try studio.tone("a.m4b"); try studio.tone("b.wav")
        privately("folders") { library.add([studio.folder]) }
        while library.isScanning { try await Task.sleep(for: .milliseconds(5)) }
        #expect(library.books.map(\.title) == ["a"] && library.songs.map(\.title) == ["b"])
        #expect(try JSONDecoder().decode([Track].self, from: Data(contentsOf: cache)).count == 2)
    }
    @Test(arguments: BookSpeed.allCases) func speedChangesTheTimeButNotTheVoice(speed: BookSpeed) async throws {
        for channels in [1, 2] as [AVAudioChannelCount] {
            player.play([try studio.tone("a\(channels).m4b", seconds: 9, rate: 22_050, channels: channels)])
            privately("bookSpeed") { player.bookSpeed = speed }
            let length = 3 + Double(channels), heard = try await listen(length)
            #expect(abs(Studio.pitch(Array(heard.suffix(88_200))) - 440) < 6)
            #expect(abs(Studio.loudness(Array(heard.suffix(88_200))) - 0.0707) < 0.007)
            #expect(abs(player.sound.currentTime - length * speed.rate) < 0.25)
        }
    }
    @Test(arguments: BookSpeed.allCases) func skippingAndPausingLeaveNoGap(speed: BookSpeed) async throws {
        privately("bookSpeed") { player.bookSpeed = speed }
        try await start(from: 5)
        for (place, hertz) in [(26.0, 800.0), (12, 500), (2, 300)] {
            try await listen(2)
            player.playPause(); player.playPause()
            try await listen(1)
            player.seek(to: place)
            let heard = Array(try await listen(0.5).prefix(8820))
            #expect(abs(Studio.pitch(heard) - hertz) < 15 && Studio.loudness(heard) > 0.07)
        }
    }
    @Test func changingTheSpeedKeepsThePlace() async throws {
        try await start(from: 12)
        try await listen(1)
        let before = player.sound.currentTime
        privately("bookSpeed") { player.bookSpeed = .faster }
        #expect(abs(player.sound.currentTime - before) < 0.05 && player.nowPlaying?.rate == 1.25)
        let now = player.nowPlaying!
        #expect(abs(now.position(at: now.asOf + 4) - now.elapsed - 5) < 0.01)
        // Songs play as fast as ever.
        player.play([try studio.tone("song.wav", seconds: 5)])
        try await listen(2)
        #expect(abs(player.sound.currentTime - 2) < 0.15 && player.nowPlaying?.rate == 1)
    }
    @Test func goesOnWhereItStopped() async throws {
        try await start(from: 12)
        #expect(abs(Studio.pitch(Array(try await listen(2).suffix(44_100))) - 500) < 8)
        let place = player.sound.currentTime
        player.play([try studio.tone("song.wav", seconds: 5)])  // something else in between
        try await listen(1)
        #expect(abs(try #require(player.bookPlaces[book.key]) - place) < 0.01 && player.bookPlaces.count == 1)
        player.play([book])
        #expect(abs(player.nowPlaying!.elapsed - place) < 0.01)
        player.stop(); #expect(player.bookPlaces.count == 1)
        player.bookPlaces["other"] = 3; #expect(LocalPlayer().bookPlaces == player.bookPlaces)
    }
    @Test func aMissingFileKeepsItsPlace() async throws {
        let gone = Track(path: "/Volumes/Unplugged/Books/Gone.m4b", modified: 0, title: "Gone", artist: "", album: "", number: 0, duration: 900)
        player.bookPlaces[gone.key] = 500
        player.play([try studio.tone("song.wav", seconds: 5)])
        try await listen(3)
        player.play([gone])
        #expect(player.nowPlaying == nil && player.bookPlaces[gone.key] == 500)
    }
    @Test func startsOverAfterItsEnd() async throws {
        privately("repeat") { player.repeatMode = .all }
        try await start(from: 38)
        #expect(player.bookPlaces[book.key] != nil)
        try await listen(3)
        #expect(player.nowPlaying?.isPlaying == false && player.nowPlaying?.elapsed == 0 && player.bookPlaces.isEmpty)
    }
    @Test func nextAndPreviousGoByChapter() async throws {
        try await start(from: 0)
        #expect(player.nowPlaying?.title == "The Lighthouse" && player.nowPlaying?.album == "Opening" && player.nowPlaying?.sequence == "1 of 3")
        func place() -> Int { Int(player.sound.currentTime.rounded()) }
        player.next(); #expect(place() == 10 && player.nowPlaying?.album == "Gəmi uzaqda" && player.nowPlaying?.sequence == "2 of 3")
        player.next(); #expect(place() == 25)
        player.next(); #expect(place() == 25 && player.nowPlaying?.isPlaying == true)  // the last one
        player.previous(); #expect(place() == 10)
        player.seek(to: 14); player.previous(); #expect(place() == 10)  // first back to its start
        player.previous(); player.previous(); #expect(place() == 0)
        // Without chapters, Previous goes to the start.
        player.play([try studio.tone("a.m4b", seconds: 9)], from: 5)
        player.next(); #expect(place() == 5)
        player.previous(); #expect(place() == 0)
    }
    @Test func theChapterChangesWhileItPlays() async throws {
        await player.chapterList.load(book)
        player.play([book], from: 9.7)
        #expect(player.nowPlaying?.sequence == "1 of 3")
        try await listen(1)
        while player.nowPlaying?.sequence != "2 of 3" { try await Task.sleep(for: .milliseconds(20)) }
    }
    @Test func shuffleLeavesBooksAlone() async throws {
        try await start()
        privately("shuffle") { player.shuffle = .albums }
        #expect(player.nowPlaying?.title == "The Lighthouse")
        player.play([book]); player.next()
        #expect(player.song == book)
        model.open(.nowPlaying)
        let bars = (0..<3).map { _ in model.press(.select); return model.bar }
        #expect(bars == [.position, .rating, .progress])
    }
    @Test func theMenuListsBooksAndChapters() async throws {
        model.open(.audiobooks); #expect(model.rows.isEmpty && model.note != nil)
        model.library.show([book])
        #expect(model.rows.map(\.title) == ["The Lighthouse"] && model.note == nil)
        model.press(.select)
        #expect(model.path.screen == .audiobook(book) && model.note == "Loading…")
        while model.rows.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.rows.map(\.title) == ["Opening", "Gəmi uzaqda", "The Last Lamp"] && model.rows.map(\.detail) == ["0:10", "0:15", "0:15"] && model.note == nil)
        model.move(to: 1); model.press(.select)
        #expect(model.path.screen == .nowPlaying && abs(player.sound.currentTime - 10) < 0.1)
        model.press(.menu)
        #expect(model.rows.first?.title == "Resume" && model.rows.first?.detail == "0:10" && model.rows.count == 4)
        player.seek(to: 30); model.move(to: 0); model.press(.select)
        #expect(abs(player.sound.currentTime - 30) < 0.1)
        // A book without chapters.
        let plain = try studio.tone("a.m4b", seconds: 9)
        await player.chapterList.load(plain)
        #expect(model.chapterRows(of: plain).map(\.title) == ["Play from the Start"])
    }
    @Test func theSpeedIsASetting() {
        model.open(.settings)
        let row = model.rows.first { $0.title == "Audiobooks" }!
        #expect(row.detail == "Normal")
        row.action(); #expect(model.path.screen == .bookSpeed && model.path.selected == 1)
        model.move(to: 2)
        privately("bookSpeed") { model.press(.select) }
        #expect(player.bookSpeed == .faster && model.rows.map(\.detail) == ["", "", "✓"])
    }
}

/// Where the sound features meet Search, Cover Flow, On-The-Go and the menu behind a held centre button.
@Suite(.timeLimit(.minutes(1))) struct SoundAndBrowsingTests {
    private func start() throws -> (Studio, PlayerModel) {
        let studio = try Studio(), model = PlayerModel(onTheGo: OnTheGo(file: studio.folder.appending(path: "playlists.json")))
        try Studio.rehearse(model.files.sound)
        privately("source") { model.choice = .files }
        return (studio, model)
    }

    @Test func aHeldCentreButtonOverLyricsBelongsToTheSong() throws {
        let (studio, model) = try start(), song = try studio.tone("a.wav", seconds: 9)
        model.library.show([song])
        model.files.play([song]); model.open(.nowPlaying)
        model.lyrics.show("la"); model.lyrics.height = 400
        while model.bar != .lyrics { model.press(.select) }
        #expect(model.hold(.select))
        model.turn(1); #expect(model.popup?.selected == 1 && model.lyrics.top == 0)  // the wheel moves the menu, not the words
        model.press(.select)
        #expect(model.path.screen == .album(song.album, by: nil) && model.bar == .progress)
        model.press(.menu); #expect(model.path.screen == .nowPlaying)  // one press is enough
    }
    @Test func theVolumeLimitStillWorksAndEndsWhenLeaving() throws {
        let (_, model) = try start()
        privately("volume", "volumeLimit") {
            model.files.volumeLimit = 100; model.files.setVolume(50)
            model.open(.volumeLimit); model.turn(1)
            #expect(model.files.volumeTrial == 53 && !model.hold(.select))
            model.press(.select); #expect(model.files.volumeLimit == 53)
            #expect(model.hold(.menu) && model.files.volumeTrial == nil)
        }
    }
    @Test func booksStayOutOfEveryOtherList() throws {
        let (studio, model) = try start(), book = AudiobookTests.book, song = try studio.tone("a.wav")
        model.library.show([book]); model.open(.music)
        #expect(model.rows.contains { $0.title == "Audiobooks" })  // also in a folder with nothing but books
        model.library.show([book, song])
        #expect(model.library.lists.byArtist.flatMap(\.songs) == [song] && model.library.lists.byPath.count == 1)
        model.openSearch(); model.search.add("Lighthouse"); #expect(model.found.isEmpty)
        model.open(.audiobooks); #expect(!model.hold(.select))  // nothing to add to On-The-Go
        model.files.play([book]); model.open(.nowPlaying); #expect(!model.hold(.select))
    }
}
