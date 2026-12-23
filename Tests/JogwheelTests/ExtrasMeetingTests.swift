import AppKit
import Testing
@testable import Jogwheel

/// Where Extras meet music, videos, slideshows, Search, On-The-Go and the backlight.
@Suite(.serialized, .timeLimit(.minutes(1))) struct ExtrasMeetingTests {
    let box: Box, model: PlayerModel
    var alarms: Alarms { model.extras.alarms }
    init() async throws {
        box = try Box(keeping: "source", "volume", "videosFolder", "photosFolder", "brightness", "slideMusic", "backlight", "combination", "screenLocked", "quizBest", "reboundBest")
        model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"), onTheGo: OnTheGo(file: box.url.appending(path: "playlists.json")))
        try Studio.rehearse(model.files.sound)
        model.files.setVolume(0)
    }
    /// Quiet, because it plays the user's own files.
    func alarm(_ list: String = "My Files") -> Alarm { Alarm(hour: 7, minute: 0, sound: .files(list), label: "Up") }
    func playVideo() async throws {
        try await box.film("Films/a.mp4", seconds: 60)
        model.media.videos.show([FoundFile(path: box.url.appending(path: "Films/a.mp4").path, folders: [])])
        model.open(.media(.videos([]))); model.press(.select)
        #expect(model.media.video.isPlaying)
    }
    func startShow() throws {
        model.media.photos.show(try ["a", "b", "c"].map { FoundFile(path: try box.photo("Pictures/\($0).jpg").path, folders: []) })
        model.open(.media(.album(nil))); model.press(.playPause)
        #expect(model.media.show.isPlaying)
    }

    // MARK: Alarms

    @Test func anAlarmStopsAVideoAndCoversIt() async throws {
        let song = try box.silence()
        model.library.show([song])
        model.files.play([song])
        try await playVideo()
        #expect(model.media.musicWaits)
        alarms.ring(alarm())
        #expect(!model.media.video.isPlaying && model.files.sound.isPlaying && model.extras.isCovering)
        model.turn(3)
        #expect(model.files.volume == 0)  // nothing under the alarm moves
        model.press(.playPause)
        #expect(alarms.ringing == nil && !model.files.sound.isPlaying)
        // The video waits where it was. Leaving it doesn't bring the alarm's music back.
        model.press(.menu); #expect(model.path.screen == .media(.video) && model.media.video.file != nil)
        model.press(.menu); #expect(model.path.screen == .media(.videos([])) && !model.files.sound.isPlaying)
    }
    @Test func anAlarmPausesASlideshow() throws {
        try startShow()
        model.library.show([try box.silence()])
        alarms.ring(alarm())
        #expect(!model.media.show.isPlaying && model.media.show.isOn && model.files.sound.isPlaying)
        model.press(.playPause); #expect(!model.media.show.isPlaying && !model.files.sound.isPlaying)
        model.press(.playPause); #expect(model.media.show.isPlaying && !model.files.sound.isPlaying)
    }
    @Test func anAlarmIsSeenOnAPlayerThatIsOffOrDark() async throws {
        model.library.show([try box.silence()])
        model.open(.songs); #expect(model.hold(.select) && model.popup != nil)
        #expect(model.hold(.playPause) && model.backlight.isOff)
        alarms.ring(alarm())
        #expect(!model.backlight.isOff && model.backlight.isLit && model.popup == nil && model.backlight.isNeeded())
        #expect(!model.hold(.playPause) && !model.backlight.isOff)
        model.press(.menu)  // one press is enough
        #expect(alarms.ringing == nil && !model.backlight.isNeeded() && model.path.screen == .nowPlaying)
    }
    @Test func typingInSearchDoesntReachBehindAnAlarm() throws {
        func key(_ letter: String) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: letter, charactersIgnoringModifiers: letter, isARepeat: false, keyCode: 0)!
        }
        let song = try box.silence()
        model.library.show([song]); model.onTheGo.add([song])
        model.openSearch(); #expect(model.type(key("s")))
        alarms.ring(alarm("On-The-Go"))  // opens Now Playing
        model.press(.menu); model.press(.menu)
        #expect(model.path.screen == .browse(.search) && model.isTyping && model.search.text == "s")
        model.extras.lock.set([1, 2, 3, 4]); model.extras.lock.lock()
        #expect(!model.type(key("x")) && !model.isTyping && model.search.text == "s" && model.highlightedName == "Screen Lock")
        model.press(.next); model.spin(40)
        #expect(model.search.text == "s" && model.search.letter == 0 && model.letter == nil)
    }
    @Test func anAlarmPlaysEveryPlaylistTheUserHas() throws {
        let songs = [try box.silence("a.wav"), try box.silence("b.wav")]
        model.library.show(songs)
        model.onTheGo.add([songs[1]]); let saved = model.onTheGo.save()
        model.onTheGo.add([songs[0]])
        try forgetting("alarms", "alarmsChecked") {
            let new = alarm()
            model.extras.alarms.list = [new]
            model.open(.extra(.alarmSound(new.id)))
            #expect(["My Files", "On-The-Go", saved].allSatisfy(model.titles.contains))
            try model.choose(saved)
            #expect(model.extras.alarms[new.id]?.sound == .files(saved))
        }
        alarms.ring(alarm(saved)); #expect(model.files.song == songs[1] && alarms.player == nil)
        model.press(.playPause)
        // Deleted since then: it beeps, rather than stay silent.
        model.onTheGo.delete(saved)
        alarms.ring(alarm(saved)); #expect(!model.files.sound.isPlaying && alarms.player != nil)
        model.press(.menu); #expect(alarms.player == nil)
    }

    // MARK: Sleep Timer

    @Test func theSleepTimerSwitchesEverythingOff() async throws {
        try startShow()
        model.library.show([try box.silence()])
        model.files.play(model.library.songs)
        alarms.onSleep()
        #expect(model.backlight.isOff && !model.media.show.isPlaying && !model.files.sound.isPlaying)
        model.press(.select); #expect(!model.backlight.isOff && !model.media.show.isPlaying)
        model.path.home()
        try await playVideo()
        alarms.onSleep()
        #expect(model.backlight.isOff && !model.media.video.isPlaying)
    }

    // MARK: Screen Lock

    @Test func theLockAndTheDarkScreenGetAlong() {
        let lock = model.extras.lock
        lock.set([1, 2, 3, 4]); lock.lock()
        #expect(!model.hold(.playPause) && !model.backlight.isOff)
        alarms.onSleep()
        #expect(model.backlight.isOff)
        model.turn(1); model.press(.select)
        #expect(!model.backlight.isOff && lock.isLocked && !lock.isEntering)  // the first press only wakes it
        model.press(.select); model.turn(1)
        #expect(lock.isEntering && lock.digits == [1, 0, 0, 0])
    }

    // MARK: Voice Memos and games

    @Test func aRecordingHasThePlayerToItself() async throws {
        let recorders = model.extras.memos.pretend(in: try box.folder("Memos"))
        let song = try box.silence()
        model.library.show([song])
        model.files.play([song])
        try await playVideo()
        _ = model.hold(.menu)
        #expect(model.files.sound.isPlaying)  // it had waited for the video
        model.open(.main); model.openExtra(.voiceMemos)
        try await wait { model.extras.memos.isAllowed == true }
        model.press(.select)
        #expect(model.path.screen == .extra(.recording) && !model.files.sound.isPlaying && !model.media.video.isPlaying)
        // The sleep timer stops what plays, but not a recording.
        alarms.onSleep()
        #expect(model.extras.memos.state == .recording && recorders().first?.isRunning == true && !model.backlight.isOff)
        // Switching off by hand ends it, rather than listen from a black screen.
        #expect(model.hold(.playPause) && model.backlight.isOff && model.extras.memos.state == .idle && model.extras.memos.memos.count == 1)
        model.press(.menu); #expect(model.path.screen == .extra(.voiceMemos))
    }
    @Test func theQuizLeavesAudiobooksOut() async throws {
        let names = ["a", "b", "c", "d", "e"]
        let songs = names.map { Track(path: "/gone/\($0).mp3", modified: 0, title: $0, artist: "Artist \($0)", album: "Album \($0)", number: 1, duration: 200) }
        let books = (0..<40).map { Track(path: "/gone/\($0).m4b", modified: 0, title: "Book \($0)", artist: "Author \($0)", album: "Book \($0)", number: 1, duration: 9000) }
        model.library.show(books)
        model.openExtra(.games); model.move(to: 2); model.press(.select)
        #expect(model.extras.games.quiz.question == nil && model.note?.contains("at least four") == true)
        model.path.home()
        model.library.show(songs + books)
        model.openQuiz()
        for _ in 0..<60 {
            let question = try #require(model.extras.games.quiz.question)
            #expect(!question.answers.contains { $0.contains("Book") || $0.contains("Author") })
            model.extras.games.quiz.start()
        }
        #expect(model.backlight.isNeeded())
        model.extras.games.quiz.stop()
        #expect(!model.backlight.isNeeded())
    }
    @Test func thereIsOneExtrasMenuWithNotes() throws {
        try model.choose("Extras")
        #expect(model.titles == ["Clocks", "Calendars", "Alarms", "Games", "Notes", "Screen Lock", "Stopwatch", "Voice Memos"])
        #expect(model.rows.count <= model.path.fits)
        try model.choose("Notes"); #expect(model.path.screen == .media(.notes([])))
    }
}
