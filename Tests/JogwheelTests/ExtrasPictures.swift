import AppKit
@preconcurrency import ScreenCaptureKit
import SwiftUI
import Testing
@testable import Jogwheel

nonisolated private let pictures = ProcessInfo.processInfo.environment["SNAPSHOT_DIR"].map { URL(fileURLWithPath: $0) }

/// Pictures of every screen of the Extras menu, with made-up data. Off by default, like the others in ManualChecks.swift: set SNAPSHOT_DIR.
@Suite(.serialized, .enabled(if: pictures != nil)) struct ExtraPictures {
    let model: PlayerModel = {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.typeface = ProcessInfo.processInfo.environment["FONT"].flatMap(Typeface.init) ?? .chicago
        model.player = .named(ProcessInfo.processInfo.environment["PLAYER"])
        model.power.battery = Battery([["Type": "InternalBattery", "Current Capacity": 80, "Max Capacity": 100, "Power Source State": "Battery Power"]])
        return model
    }()

    /// The real window. An app may photograph its own without permission.
    func shot(_ name: String) async throws {
        let window = DevicePanel(model: model)
        if let screen = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) { window.setFrameOrigin(NSPoint(x: screen.frame.midX, y: screen.frame.midY - 230)) }
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(200))
        let shown = try await SCShareableContent.currentProcess.windows.first { $0.windowID == CGWindowID(window.windowNumber) }
        let settings = SCStreamConfiguration()
        (settings.width, settings.height) = (Int(window.frame.width) * 2, Int(window.frame.height) * 2)
        settings.showsCursor = false
        settings.ignoreShadowsSingleWindow = true
        settings.colorSpaceName = CGColorSpace.sRGB
        let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: try #require(shown)), configuration: settings)
        try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: pictures!.appending(path: "extras-\(name).png"))
    }
    func screen(_ extra: Extra, row: Int = 0, _ name: String) async throws {
        model.open(.extra(extra)); model.move(to: row)
        try await shot(name)
        _ = model.hold(.menu)
    }

    @Test func clocks() async throws {
        let clocks = model.extras.clocks, before = (clocks.zones, clocks.hour24, clocks.inTitle)
        defer { (clocks.zones, clocks.hour24, clocks.inTitle) = before }
        try await screen(.menu, "menu")
        try await screen(.reset, row: 1, "reset")
        model.open(.settings); model.move(to: 99); try await shot("settings-end"); _ = model.hold(.menu)
        (clocks.zones, clocks.hour24) = (["America/New_York", "Asia/Tokyo", "Europe/London", "America/Argentina/Buenos_Aires", "Australia/Sydney"], false)
        try await screen(.clocks, row: 1, "clocks")
        try await screen(.clocks, row: 5, "clocks-end")
        try await screen(.clock("Asia/Tokyo"), row: 1, "clocks-one")
        try await screen(.regions, "clocks-regions")
        try await screen(.cities("Asia"), row: 12, "clocks-cities")
        clocks.inTitle = true
        try await screen(.dateAndTime, row: 1, "date-and-time")
        try await shot("time-in-title")
        clocks.hour24 = true
        try await screen(.clocks, row: 2, "clocks-24-hours")
    }

    @Test func alarms() async throws {
        let alarms = model.extras.alarms, clocks = model.extras.clocks, before = (alarms.list, clocks.hour24)
        defer { (alarms.list, clocks.hour24) = before; alarms.silence() }
        clocks.hour24 = false
        alarms.list = []
        try await screen(.alarms, "alarms-none")
        let wake = Alarm(hour: 7, minute: 30, repeats: .weekdays, label: "Wake up")
        alarms.list = [wake, Alarm(isOn: false, day: .init(year: 2027, month: 1, day: 5), hour: 18, minute: 0, repeats: .once, label: "Appointment"), Alarm(hour: 22, minute: 15)]
        try await screen(.alarms, row: 2, "alarms")
        try await screen(.alarm(wake.id), row: 3, "alarms-one")
        try await screen(.alarmTime(wake.id), "alarms-time")
        try await screen(.alarmDate(wake.id), "alarms-date")
        try await screen(.alarmRepeat(wake.id), row: 2, "alarms-repeat")
        try await screen(.alarmSound(wake.id), "alarms-sound")
        try await screen(.alarmTones(wake.id), "alarms-tones")
        try await screen(.alarmLabel(wake.id), row: 1, "alarms-label")
        try await screen(.sleepTimer, row: 2, "alarms-sleep-timer")
        alarms.ring(Alarm(hour: 7, minute: 30, sound: .files("My Files"), label: "Wake up"))
        try await shot("alarms-ringing")
    }

    @Test func stopwatch() async throws {
        let watch = model.extras.stopwatch, start = ContinuousClock.now - .seconds(754)
        watch.deleteAll()
        defer { watch.deleteAll() }
        try await screen(.timer, "stopwatch-new")
        for laps in [[61.2, 58.9, 63.4], [240]] {
            watch.startOrStop(at: start)
            var time = 0.0
            for lap in laps { time += lap; _ = watch.recordLap(at: start + .seconds(time)) }
            watch.startOrStop(at: start + .seconds(time + 20))
            watch.startOver()
        }
        watch.startOrStop(at: start)
        for lap in [181.0, 366, 547.5, 733] { _ = watch.recordLap(at: start + .seconds(lap)) }
        try await screen(.timer, "stopwatch-running")
        watch.startOrStop()
        try await screen(.stopwatch, "stopwatch")
        try await screen(.log(watch.current!.id), "stopwatch-log")
        try await screen(.logMenu(watch.current!.id), "stopwatch-log-menu")
    }

    @Test func calendars() async throws {
        let calendars = model.extras.calendars, morning = Calendars.wholeDay(.now).start + 32_400, before = model.extras.clocks.hour24
        defer { model.extras.clocks.hour24 = before }
        model.extras.clocks.hour24 = false
        calendars.source = .fake(.declined)
        await calendars.load()
        try await screen(.calendars, "calendars-declined")
        func event(_ title: String, _ hours: Double, _ length: Double, day: Double = 0, isAllDay: Bool = false, place: String = "", notes: String = "") -> CalendarSource.Event {
            .init(id: title, title: title, start: morning + (day * 24 + hours) * 3600, end: morning + (day * 24 + hours + length) * 3600, isAllDay: isAllDay, place: place, notes: notes, calendar: "Home")
        }
        let concert = event("The Pilots at the Lighthouse", 11, 2.5, place: "Harbour Street 12", notes: "Doors open at seven. Bring the tickets, and something warm for the way back.")
        calendars.source = .fake(.allowed, [concert, event("Dentist", 0, 1), event("Mara's birthday", -9, 24, isAllDay: true), event("Rehearsal", 2, 1, day: -4), event("Train", 5, 3, day: 3), event("Ferry", 5, 3, day: -9)])
        await calendars.load()
        try await screen(.calendars, row: 1, "calendars")
        await calendars.open(nil)
        try await screen(.month, "calendars-month")
        try await screen(.day(.now), row: 2, "calendars-day")
        try await screen(.event(concert), "calendars-event")
    }

    @Test func screenLock() async throws {
        let lock = model.extras.lock, keys = ["combination", "screenLocked"]
        defer { keys.forEach(UserDefaults.standard.removeObject) }
        lock.turn(4); lock.move(1); lock.turn(7)
        try await screen(.combination(.new), "lock-new")
        lock.start(problem: "That wasn't the same. Try again.")
        try await screen(.combination(.confirm([1, 2, 3, 4])), "lock-confirm")
        lock.set([1, 2, 3, 4])
        try await screen(.screenLock, "lock-menu")
        lock.lock()
        try await shot("lock-locked")
        lock.isEntering = true
        try await shot("lock-enter")
        lock.start(problem: "Wrong combination. Try again.")
        try await shot("lock-wrong")
        lock.unlock()
    }

    @Test func voiceMemos() async throws {
        let memos = model.extras.memos, folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())"), recorders = memos.pretend(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        memos.ask = { false }
        await memos.load()
        try await screen(.voiceMemos, "memos-declined")
        memos.ask = { true }
        await memos.load()
        for _ in 0..<3 { memos.start(); memos.save() }
        try await screen(.voiceMemos, row: 2, "memos")
        try await screen(.memo(memos.memos[0].file), "memos-one")
        memos.start(); recorders().last!.currentTime = 83
        try await screen(.recording, "memos-recording")
        memos.pauseOrResume()
        try await screen(.recording, row: 1, "memos-paused")
        memos.save()
    }

    @Test func solitaire() async throws {
        var dice = Dice(seed: 11), game = Solitaire(deck: Card.deck.shuffled(using: &dice))
        model.extras.games.solitaire = game
        try await screen(.solitaire, "solitaire-new")
        // Plays sensibly for a while: whatever can move moves, otherwise a card from the stock.
        for turn in 0..<260 {
            let useful = game.places.first { place in
                guard let to = game.targets(from: place).first else { return false }
                if case .foundation = to { return true }
                if case .column(_, let card) = place { return card == 0 }
                return true
            }
            let goal = useful ?? .stock
            while game.cursor != goal { _ = game.turn(1) }
            _ = game.press()
            if turn > 60, let held = game.held, game.cards(at: held).count > 1 { break }
            if game.held != nil { _ = game.press() }
        }
        model.extras.games.solitaire = game
        try await screen(.solitaire, "solitaire-holding")
        _ = game.putBack()
        while game.cursor == .stock || game.cursor == .waste { _ = game.turn(1) }
        model.extras.games.solitaire = game
        try await screen(.solitaire, "solitaire")
        try await screen(.solitaireMenu, "solitaire-menu")
    }

    @Test func rebound() async throws {
        let game = model.extras.games.rebound, best = UserDefaults.standard.object(forKey: "reboundBest")
        defer { UserDefaults.standard.set(best, forKey: "reboundBest") }
        try await screen(.rebound, "rebound-start")
        game.press()
        for _ in 0..<1500 { game.turn(game.ball.x > game.paddle + 5 ? 1 : game.ball.x < game.paddle - 5 ? -1 : 0); game.step(0.02) }
        try await screen(.rebound, "rebound")
        game.pause()
        try await screen(.rebound, "rebound-paused")
        for _ in 0..<9000 where game.state != .over { if game.state != .playing { game.press() }; game.turn(game.ball.x > 113 ? -9 : 9); game.step(0.02) }
        try await screen(.rebound, "rebound-over")
    }

    @Test(.timeLimit(.minutes(1))) func quiz() async throws {
        let quiz = model.extras.games.quiz, best = UserDefaults.standard.object(forKey: "quizBest"), folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        defer { quiz.stop(); UserDefaults.standard.set(best, forKey: "quizBest"); try? FileManager.default.removeItem(at: folder) }
        try await screen(.games, row: 2, "games")
        model.openQuiz()
        try await shot("quiz-too-few")
        _ = model.hold(.menu)
        // A real, silent file, so that there are songs to listen to as well.
        let file = try ManualChecks().silentSong(in: folder).path
        let names = [("Harbour Lights", "Mara Quill", "Low Tide"), ("Fog Signal", "The Pilots", "North"), ("Ağ gəmi", "Dəniz", "Xəzər"), ("Puddles", "Lena Voss", "After the Rain"), ("Songs from the Lighthouse at the End of the World", "Orla Finch", "Salt"), ("Last Tram", "Nine Lamps", "City")]
        model.library.show(names.map { Track(path: file, modified: 0, title: $0.0, artist: $0.1, album: $0.2, number: 1, duration: 213) })
        quiz.pause = .seconds(60)
        for wantsClip in [true, false] {
            for isAnswered in [false, true] {  // closing the window of a picture ends the round
                model.openQuiz()
                while (quiz.question?.clip != nil) != wantsClip { quiz.start() }
                if isAnswered { quiz.answer((quiz.question!.right + 1) % 4) }
                try await shot("quiz-\(wantsClip ? "listen" : "question")\(isAnswered ? "-wrong" : "")")
                _ = model.hold(.menu)
            }
        }
        quiz.pause = .zero
        model.openQuiz()
        while !quiz.isOver { if let question = quiz.question, quiz.picked == nil { quiz.answer(quiz.number % 4 == 0 ? (question.right + 1) % 4 : question.right) }; try await Task.sleep(for: .milliseconds(1)) }
        try await shot("quiz-over")
        _ = model.hold(.menu)
    }

    /// An alarm during a video, which has no title bar of its own.
    @Test func alarmOverAVideo() async throws {
        let box = try Box(keeping: "source", "volume")
        try await box.film("a.mp4", seconds: 60)
        model.files.setVolume(0)
        model.media.videos.show([FoundFile(path: box.url.appending(path: "a.mp4").path, folders: [])])
        model.open(.media(.videos([]))); model.press(.select)
        try await shot("video")
        // A tone, because a playlist opens Now Playing.
        model.extras.alarms.ring(Alarm(hour: 7, minute: 30, label: "Wake up"))
        model.extras.alarms.player?.volume = 0
        #expect(model.path.screen == .media(.video))
        try await shot("video-alarm")
        model.press(.playPause)
        try await shot("video-after-alarm")
        _ = model.hold(.menu)
    }
}
