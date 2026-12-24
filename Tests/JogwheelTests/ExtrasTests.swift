import Foundation
import Testing
@testable import Jogwheel

/// Forgets these settings, now and when the test is over.
func forgetting(_ keys: String..., during test: () throws -> Void) rethrows {
    func forget() { keys.forEach(UserDefaults.standard.removeObject) }
    forget()
    defer { forget() }
    try test()
}

extension PlayerModel {
    func choose(_ title: String) throws { try #require(rows.first { $0.title == title }, "no \(title) in \(rows.map(\.title))").action() }
    func detail(_ title: String) -> String? { rows.first { $0.title == title }?.detail }
    var titles: [String] { rows.map(\.title) }
}

func date(_ text: String, _ zone: String = "UTC") -> Date {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = TimeZone(identifier: zone); format.dateFormat = "yyyy-MM-dd HH:mm"
    return format.date(from: text)!
}

@Suite struct ClockTests {
    @Test func timesReadLikeAClock() {
        let utc = TimeZone(identifier: "UTC")!
        #expect(["2026-12-23 00:05", "2026-12-23 09:30", "2026-12-23 12:00", "2026-12-23 23:59"].map { Clocks.time(date($0), in: utc, hour24: false) } == ["12:05 AM", "9:30 AM", "12:00 PM", "11:59 PM"])
        #expect(["2026-12-23 00:05", "2026-12-23 23:59"].map { Clocks.time(date($0), in: utc, hour24: true) } == ["0:05", "23:59"])
    }
    @Test func citiesHaveNamesPeopleKnow() {
        #expect(["Asia/Hong_Kong", "America/Argentina/Buenos_Aires", "Asia/Calcutta"].map(Cities.name) == ["Hong Kong", "Buenos Aires", "Kolkata"])
        #expect(Cities.regions.map(\.name).contains("Europe") && Cities.regions.allSatisfy { Set($0.zones.map(Cities.name)).count == $0.zones.count })
        #expect(Cities.regions.flatMap(\.zones).allSatisfy { TimeZone(identifier: $0) != nil })
    }
    @Test func anotherZoneCanBeADayAheadOrBehind() {
        func word(_ time: String, _ zone: String) -> String { Clocks.dayWord(date(time), in: TimeZone(identifier: zone)!, from: TimeZone(identifier: "UTC")!) }
        #expect(word("2026-12-23 18:00", "Asia/Tokyo") == "Tomorrow" && word("2026-12-23 10:00", "Asia/Tokyo") == "Today")
        #expect(word("2026-12-23 02:00", "America/New_York") == "Yesterday" && word("2026-12-31 18:00", "Asia/Tokyo") == "Tomorrow")
    }
    @Test func clocksAreAddedLastAndCanBeDeleted() throws {
        try forgetting("clocks") {
            let model = PlayerModel()
            model.open(.extra(.menu)); try model.choose("Clocks")
            for (region, city) in [("Asia", "Tokyo"), ("Europe", "Paris"), ("Asia", "Tokyo")] {
                model.press(.select); try model.choose("Add"); try model.choose(region); try model.choose(city)
                #expect(model.path.screen == .extra(.clocks) && model.highlighted?.title == city)
            }
            #expect(Array(PlayerModel().extras.clocks.zones) == ["Asia/Tokyo", "Europe/Paris"])  // remembered, and only once each
            model.move(to: 0); model.press(.select)
            #expect(model.titles == ["Add"])  // the Mac's own clock stays
            model.press(.menu); model.move(to: 1); model.press(.select); try model.choose("Delete")
            #expect(model.path.screen == .extra(.clocks) && model.titles.dropFirst() == ["Paris"])
        }
    }
    @Test func dateAndTimeIsInSettings() throws {
        try forgetting("hour24", "timeInTitle") {
            let model = PlayerModel(), before = model.extras.clocks.hour24
            model.open(.settings); try model.choose("Date & Time")
            #expect(model.detail("Time in Title") == "Off" && model.detail("24 Hour Clock") == (before ? "On" : "Off"))
            try model.choose("24 Hour Clock"); try model.choose("Time in Title")
            #expect(Clocks().hour24 == !before && Clocks().inTitle)
        }
    }
    @Test func extrasCanBeAddedToTheMainMenu() throws {
        try forgetting("mainMenu", "mainMenuOffered") {
            let model = PlayerModel()
            model.open(.mainMenu)
            for item in MainItem.ofExtras { try model.choose(item.title) }
            model.press(.menu)
            for item in MainItem.ofExtras {
                try model.choose(item.title)
                #expect(model.path.screen != .extra(.menu) && model.path.screen != .main, "\(item)")
                _ = model.hold(.menu)
            }
        }
    }
}

@Suite struct AlarmTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.timeZone, calendar.locale) = (TimeZone(identifier: "UTC")!, Locale(identifier: "en_US"))
        return calendar
    }()
    func alarm(_ repeats: Alarm.Repeats = .once, day: Alarm.Day? = nil, at hour: Int = 7) -> Alarm { Alarm(day: day, hour: hour, minute: 0, repeats: repeats) }
    func next(_ alarm: Alarm, after time: String) -> Date? { alarm.next(after: date(time), in: Self.utc) }

    @Test func withoutADateItGoesOffTheNextTime() {
        #expect(next(alarm(), after: "2026-12-23 06:00") == date("2026-12-23 07:00"))
        #expect(next(alarm(), after: "2026-12-23 07:00") == date("2026-12-24 07:00"))
        var off = alarm(); off.isOn = false
        #expect(next(off, after: "2026-12-23 06:00") == nil)
    }
    @Test func aDateIsKept() {
        let once = alarm(day: .init(year: 2027, month: 1, day: 5))
        #expect(next(once, after: "2026-12-23 06:00") == date("2027-01-05 07:00") && next(once, after: "2027-01-05 07:00") == nil)
        let daily = alarm(.everyDay, day: .init(year: 2027, month: 1, day: 5))  // starts on that day
        #expect(next(daily, after: "2026-12-23 06:00") == date("2027-01-05 07:00") && next(daily, after: "2027-03-01 09:00") == date("2027-03-02 07:00"))
    }
    @Test func weekdaysAndWeekends() {  // December 25, 2026 is a Friday
        #expect(next(alarm(.weekdays), after: "2026-12-25 06:00") == date("2026-12-25 07:00") && next(alarm(.weekdays), after: "2026-12-25 08:00") == date("2026-12-28 07:00"))
        #expect(next(alarm(.weekends), after: "2026-12-21 08:00") == date("2026-12-26 07:00") && next(alarm(.weekends), after: "2026-12-27 08:00") == date("2027-01-02 07:00"))
    }
    @Test func weeksMonthsAndYearsCountFromTheDate() {
        #expect(next(alarm(.everyWeek, day: .init(year: 2026, month: 12, day: 23)), after: "2027-02-01 08:00") == date("2027-02-03 07:00"))
        let last = alarm(.everyMonth, day: .init(year: 2027, month: 1, day: 31))
        #expect(next(last, after: "2027-02-01 08:00") == date("2027-02-28 07:00") && next(last, after: "2027-02-28 08:00") == date("2027-03-31 07:00"))
        #expect(next(alarm(.everyYear, day: .init(year: 2028, month: 2, day: 29)), after: "2028-03-01 08:00") == date("2029-02-28 07:00"))
    }
    @Test func itCanFollowAnotherClock() {
        var tokyo = alarm(); tokyo.zone = "Asia/Tokyo"
        #expect(next(tokyo, after: "2026-12-23 06:00") == date("2026-12-23 22:00"))
    }
    @Test func theWheelTurnsEachPartByItself() {
        let now = date("2026-12-23 12:00"), start = alarm(day: .init(year: 2027, month: 1, day: 31), at: 23)
        #expect(DatePart.month.turn(start, by: 1, now: now).day == .init(year: 2027, month: 2, day: 28))
        #expect(DatePart.month.turn(start, by: -1, now: now).day == .init(year: 2027, month: 12, day: 31))
        #expect(DatePart.day.turn(start, by: 1, now: now).day == .init(year: 2027, month: 1, day: 1))
        #expect(DatePart.year.turn(start, by: -9, now: now).day?.year == 2026)
        #expect(DatePart.month.text(start, start.day!, hour24: true) == "Jan")
        #expect(DatePart.hour.turn(start, by: 1, now: now).hour == 0 && DatePart.half.turn(start, by: 1, now: now).hour == 11)
        #expect(DatePart.minute.turn(start, by: -1, now: now).minute == 59 && DatePart.minute.turn(start, by: -1, now: now).hour == 23)
    }

    @Test func goesOffOnceAndIsThenOff() {
        forgetting("alarms", "alarmsChecked") {
            let alarms = Alarms(), soon = Date.now + 3600
            var rung: [String] = [], missed: [String] = []
            alarms.onRing = { rung.append($0.label) }
            alarms.onMissed = { alarm, _ in missed.append(alarm.label) }
            @MainActor func add(_ label: String, _ repeats: Alarm.Repeats, in minutes: Double) {
                let parts = Clocks.gregorian.dateComponents([.hour, .minute], from: soon + minutes * 60)
                alarms.list.append(Alarm(hour: parts.hour!, minute: parts.minute!, repeats: repeats, sound: .files("My Files"), label: label))
            }
            add("once", .once, in: 0); add("daily", .everyDay, in: 0); add("later", .once, in: 120)
            alarms.check(at: soon - 120); #expect(rung.isEmpty)
            alarms.check(at: soon + 1)
            #expect(Set(rung) == ["once", "daily"] && missed.isEmpty && alarms.list.map(\.isOn) == [false, true, true])
            #expect(alarms.ringing != nil)
            alarms.check(at: soon + 60); #expect(rung.count == 2)  // not again
            // The Mac slept through this one.
            alarms.check(at: soon + 9000); #expect(rung.count == 2 && missed == ["later"])
            #expect(Alarms().list == alarms.list)  // remembered
        }
    }
    @Test func theSleepTimerStopsTheMusic() {
        let alarms = Alarms()
        var stopped = 0
        alarms.onSleep = { stopped += 1 }
        alarms.sleepsAt = .now + 900
        alarms.check(at: .now + 890); #expect(stopped == 0)
        alarms.check(at: .now + 901); #expect(stopped == 1 && alarms.sleepsAt == nil)
        alarms.check(at: .now + 999); #expect(stopped == 1)
    }
    @Test func aTimerIsOnlySetWhileItIsNeeded() async throws {
        let alarms = Alarms()
        var stopped = false
        alarms.onSleep = { stopped = true }
        alarms.start()
        defer { alarms.stop() }
        alarms.sleepsAt = .now + 0.2
        for _ in 0..<100 where !stopped { try await Task.sleep(for: .milliseconds(20)) }
        #expect(stopped)
    }
    @Test func anyButtonEndsItEvenOnHold() {
        let model = PlayerModel()
        model.isLocked = true
        model.extras.alarms.ring(Alarm(hour: 7, minute: 0, sound: .files("My Files")))
        #expect(model.extras.isCovering)
        model.press(.select)
        #expect(!model.extras.isCovering && model.message == nil && model.path.screen == .main)
    }
    @Test func everyToneCanBePlayed() {
        for name in Tone.names { #expect((Tone.player(name)?.duration ?? 0) > 0.3, "\(name)") }
        #expect(Tone.player("gone")?.duration == Tone.player(Tone.beep)?.duration)  // never silent
    }
    @Test func settingOneFromTheMenus() throws {
        try forgetting("alarms", "alarmsChecked", "hour24") {
            let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"), account: SpotifyLibrary(access: ("token", .distantFuture)) { _ in throw URLError(.notConnectedToInternet) })
            model.extras.clocks.hour24 = true
            model.library.show([Track(path: "/a", modified: 0, title: "Compass", artist: "", album: "", number: 0, duration: 1)])
            model.open(.extra(.menu)); try model.choose("Alarms"); try model.choose("Create Alarm")
            #expect(model.titles == ["Alarm", "Date", "Time", "Repeat", "Sound", "Label", "Delete"])
            var alarm: Alarm { model.extras.alarms.list[0] }
            try model.choose("Time")
            let before = alarm
            model.turn(2); model.press(.select); model.turn(5); model.press(.select)  // the centre button leaves after the last part
            #expect(alarm.hour == (before.hour + 2) % 24 && alarm.minute == 5 && model.path.screen == .extra(.alarm(alarm.id)))
            try model.choose("Repeat"); try model.choose("Every Week")
            #expect(alarm.repeats == .everyWeek && alarm.day != nil && model.detail("Repeat") == "Every Week")
            try model.choose("Sound"); try model.choose("My Files")
            #expect(alarm.sound == .files("My Files"))
            try model.choose("Label"); try model.choose("Wake up")
            model.press(.menu)
            #expect(model.titles == ["Create Alarm", "Sleep Timer", "\(alarm.hour):05 Wake up"])
            model.move(to: 2); model.press(.select); try model.choose("Delete")
            #expect(model.titles.count == 2 && model.path.screen == .extra(.alarms) && model.path.selected == 1)
            try model.choose("Sleep Timer"); try model.choose("30 Minutes")
            #expect(model.path.screen == .extra(.alarms) && model.detail("Sleep Timer")?.hasPrefix("until") == true)
        }
    }
    @Test func turningAnOldOneOnGivesItANewChance() throws {
        try forgetting("alarms", "alarmsChecked") {
            let model = PlayerModel()
            var old = alarm(day: .init(year: 2020, month: 1, day: 1)); old.isOn = false
            model.extras.alarms.list = [old]
            model.open(.extra(.alarm(old.id)))
            try model.choose("Alarm")
            #expect(model.extras.alarms[old.id]?.next(after: .now) != nil && model.note == nil)
        }
    }
}

@Suite struct StopwatchTests {
    @Test func timesReadLikeAStopwatch() {
        #expect([0, 9.96, 61.25, 3723.4].map(Stopwatch.text) == ["00:00.0", "00:09.9", "01:01.2", "1:02:03.4"])
    }
    @Test func lapsAndPausesAddUp() {
        forgetting("stopwatch", "stopwatchSessions") {
            let watch = Stopwatch(), start = ContinuousClock.now
            func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }
            #expect(!watch.recordLap(at: at(0)))
            watch.startOrStop(at: at(0))
            #expect(watch.recordLap(at: at(10)) && watch.recordLap(at: at(22)))
            watch.startOrStop(at: at(30))
            #expect(!watch.isRunning && watch.elapsed(at: at(99)) == 30 && !watch.recordLap(at: at(99)))
            watch.startOrStop(at: at(100))
            #expect(watch.lap(at: at(101)) == 9)  // the pause doesn't count
            watch.startOrStop(at: at(102))
            #expect(watch.current?.allLaps == [10, 12, 10])
            #expect(Stopwatch().current == watch.current)  // remembered
        }
    }
    @Test func theMenusFollowTheGuide() throws {
        try forgetting("stopwatch", "stopwatchSessions") {
            let model = PlayerModel(), watch = model.extras.stopwatch
            model.open(.extra(.menu)); try model.choose("Stopwatch")
            #expect(model.path.screen == .extra(.timer))
            model.press(.playPause); #expect(watch.isRunning)
            model.press(.select); #expect(watch.current?.laps.count == 1)
            model.press(.menu); #expect(watch.isRunning && model.path.screen == .extra(.menu))
            try model.choose("Stopwatch"); #expect(model.titles == ["Timer", "New Timer"])
            try model.choose("Timer"); #expect(watch.isRunning)
            model.press(.playPause); model.press(.menu)
            #expect(model.titles == ["Resume", "New Timer", "Current Log"])
            try model.choose("New Timer"); #expect(!watch.isRunning && watch.current == nil && watch.sessions.count == 1)
            model.press(.playPause); model.press(.playPause); model.press(.menu)
            #expect(model.titles.count == 4)
            model.move(to: 3); model.press(.select)
            #expect(model.titles.prefix(6) == ["Date", "Started", "Total", "Shortest Lap", "Longest Lap", "Average Lap"])
            model.press(.select); try model.choose("Delete Log")
            #expect(model.path.screen == .extra(.stopwatch) && watch.sessions.isEmpty && watch.current != nil && model.path.selected == 2)
            try model.choose("Current Log"); model.press(.select); try model.choose("Clear Logs")
            #expect(model.titles == ["New Timer"])
        }
    }
}

extension CalendarSource {
    /// Made-up calendars. Nothing here asks macOS.
    static func fake(_ access: Access = .allowed, allow: Bool = true, _ events: [Event] = []) -> CalendarSource {
        CalendarSource(access: { access }, ask: { allow }, lists: { [List(id: "home", name: "Home"), List(id: "work", name: "Work")] },
                       events: { time, id in events.filter { $0.start < time.end && $0.end > time.start && (id == nil || $0.calendar == id) } })
    }
}

@Suite struct CalendarTests {
    func day(_ text: String) -> DateInterval { Calendars.wholeDay(date(text, TimeZone.current.identifier)) }
    func event(_ title: String, _ start: String, _ end: String, isAllDay: Bool = false) -> CalendarSource.Event {
        .init(id: title, title: title, start: date(start, TimeZone.current.identifier), end: date(end, TimeZone.current.identifier), isAllDay: isAllDay)
    }

    @Test func monthsStartOnTheRightWeekday() {
        var calendar = AlarmTests.utc
        let december = calendar.dateInterval(of: .month, for: date("2026-12-23 12:00"))!  // begins on a Tuesday
        calendar.firstWeekday = 2
        let weeks = Calendars.weeks(of: december, calendar)
        #expect(weeks.count == 5 && weeks.allSatisfy { $0.count == 7 } && weeks[0][0] == nil && weeks[0][1] == december.start && weeks.joined().compactMap(\.self).count == 31)
        calendar.firstWeekday = 1
        #expect(Calendars.weeks(of: december, calendar)[0][2] == december.start)
    }
    @Test func eventsBelongToEveryDayTheyTouch() {
        let party = event("Party", "2026-12-23 22:00", "2026-12-24 02:00"), call = event("Call", "2026-12-23 09:00", "2026-12-23 09:00"), midnight = event("Late", "2026-12-23 22:00", "2026-12-24 00:00")
        #expect(party.isOn(day("2026-12-23 00:00")) && party.isOn(day("2026-12-24 00:00")) && !party.isOn(day("2026-12-25 00:00")))
        #expect(call.isOn(day("2026-12-23 00:00")) && !midnight.isOn(day("2026-12-24 00:00")))
    }
    @Test func timesAreShortInListsAndWholeOnTheEvent() {
        forgetting("hour24") {
            let clocks = Clocks(); clocks.hour24 = true
            let party = event("Party", "2026-12-23 22:00", "2026-12-24 02:00"), trip = event("Trip", "2026-12-23 00:00", "2026-12-26 00:00", isAllDay: true)
            #expect(clocks.brief(party, on: party.start) == "22:00" && clocks.brief(party, on: party.end) == "until 2:00" && clocks.brief(trip, on: party.end) == "All day")
            #expect(clocks.span(party) == "Wed, Dec 23, 2026, 22:00 to Thu, Dec 24, 2026, 2:00" && clocks.span(trip) == "Wed, Dec 23, 2026 to Fri, Dec 25, 2026")
        }
    }
    @Test func asksOnlyWhenOpenedAndExplainsARefusal() async {
        let model = PlayerModel(), calendars = model.extras.calendars
        calendars.source = .fake(.unknown, allow: false)
        #expect(calendars.access == .unknown)
        model.open(.extra(.calendars)); await calendars.load()
        #expect(model.rows.isEmpty && model.note?.contains("System Settings") == true)
        calendars.source = .fake()  // allowed in System Settings since
        await calendars.load()
        #expect(model.titles == ["All Calendars", "Home", "Work"] && model.note == nil)
    }
    @Test func aDayLeadsToItsEvents() async throws {
        let model = PlayerModel(), calendars = model.extras.calendars, noon = Calendars.wholeDay(.now).start + 43_200
        let lunch = CalendarSource.Event(id: "1", title: "Lunch", start: noon, end: noon + 3600, calendar: "home"), work = CalendarSource.Event(id: "2", title: "Review", start: noon - 7200, end: noon, calendar: "work")
        calendars.source = .fake(allow: true, [lunch, work])
        await calendars.load()
        model.open(.extra(.month)); await calendars.open(nil)
        model.press(.select); #expect(model.titles == ["Review", "Lunch"])
        model.press(.select); #expect(model.path.screen == .extra(.event(work)))
        model.press(.menu); model.press(.menu)
        await calendars.open("home"); #expect(calendars.events == [lunch])
        model.turn(1); model.press(.next); model.press(.previous); model.turn(-1)
        #expect(Clocks.gregorian.isDate(calendars.day, inSameDayAs: .now) || Clocks.gregorian.component(.day, from: .now) >= 28)
    }
    /// macOS ends an app that asks without saying why.
    @Test func theAppSaysWhyItAsks() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Resources").standardized
        func read(_ name: String) throws -> [String: Any] { try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: folder.appending(path: name)), format: nil) as? [String: Any]) }
        for (text, permission) in [("NSCalendarsFullAccessUsageDescription", "com.apple.security.personal-information.calendars"), ("NSMicrophoneUsageDescription", "com.apple.security.device.audio-input"),
                                   ("NSCameraUsageDescription", "com.apple.security.device.camera")] {
            let why = try read("Info.plist")[text] as? String, isAllowed = try read("Jogwheel.entitlements")[permission] as? Bool
            #expect(why?.isEmpty == false && isAllowed == true)
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct ScreenLockTests {
    /// Turns the wheel to each digit, and presses the centre button after each.
    func enter(_ digits: [Int], _ model: PlayerModel) { for digit in digits { model.turn(digit); model.press(.select) } }
    func model() -> PlayerModel { let model = PlayerModel(); model.extras.lock.askMac = { false }; return model }

    @Test func setLockAndUnlock() throws {
        try forgetting("combination", "screenLocked") {
            let model = model(), lock = model.extras.lock
            model.open(.extra(.menu)); try model.choose("Screen Lock")
            #expect(model.path.screen == .extra(.combination(.new)))
            enter([1, 2, 3, 4], model)
            #expect(model.path.screen == .extra(.combination(.confirm([1, 2, 3, 4]))))
            enter([1, 2, 3, 5], model)
            #expect(!lock.isSet && lock.problem != nil && lock.place == 0)
            enter([1, 2, 3, 4], model)
            #expect(lock.isSet && model.path.screen == .extra(.screenLock) && model.highlighted?.title == "Lock")
            model.press(.select)
            #expect(lock.isLocked && model.highlighted == nil)
            // Nothing works but the way in.
            for button in [WheelButton.menu, .next, .previous, .playPause] { model.press(button) }
            #expect(!model.hold(.menu) && model.path.screen == .extra(.screenLock) && !lock.isEntering)
            model.turn(1); #expect(model.path.selected == 0)
            model.press(.select); enter([9, 9, 9, 9], model)
            #expect(lock.isLocked && lock.problem == "Wrong combination. Try again.")
            #expect(PlayerModel().extras.lock.isLocked)  // a restart doesn't help
            model.press(.menu); #expect(!lock.isEntering && lock.isLocked)
            model.press(.select); enter([1, 2, 3, 4], model)
            #expect(!lock.isLocked && !PlayerModel().extras.lock.isLocked)
        }
    }
    @Test func theCombinationIsNotSavedAsIs() throws {
        try forgetting("combination") {
            let lock = ScreenLock(); lock.set([1, 2, 3, 4])
            let first = try #require(UserDefaults.standard.data(forKey: "combination"))
            #expect(first.range(of: Data("1234".utf8)) == nil && first.range(of: Data([1, 2, 3, 4])) == nil)
            lock.set([1, 2, 3, 4])
            #expect(UserDefaults.standard.data(forKey: "combination") != first && lock.isRight([1, 2, 3, 4]) && !lock.isRight([4, 3, 2, 1]))
        }
    }
    @Test func theMacUnlocksItWhenTheCombinationIsForgotten() async {
        func forget() { ["combination", "screenLocked"].forEach(UserDefaults.standard.removeObject) }
        forget(); defer { forget() }
        let model = PlayerModel(), lock = model.extras.lock
        lock.set([1, 2, 3, 4]); lock.lock()
        forget()  // this test waits, and players that others make meanwhile mustn't start locked
        lock.askMac = { false }
        model.press(.select); model.press(.playPause); for _ in 0..<20 { await Task.yield() }
        #expect(lock.isLocked)
        lock.askMac = { true }
        model.press(.playPause); while lock.isLocked { await Task.yield() }
        // Reset asks for the old one, which the Mac can stand in for as well.
        model.open(.extra(.screenLock)); model.move(to: 1); model.press(.select)
        #expect(model.path.screen == .extra(.combination(.check)))
        model.press(.playPause); while model.path.screen != .extra(.combination(.new)) { await Task.yield() }
        enter([5, 5, 5, 5], model); enter([5, 5, 5, 5], model)
        #expect(lock.isRight([5, 5, 5, 5]) && model.path.screen == .extra(.screenLock))
    }
    @Test func anAlarmStillEndsWhileLocked() {
        forgetting("combination", "screenLocked") {
            let model = model()
            model.extras.lock.set([0, 0, 0, 0]); model.extras.lock.lock()
            model.extras.alarms.ring(Alarm(hour: 7, minute: 0, sound: .files("My Files")))
            model.press(.menu)
            #expect(model.extras.alarms.ringing == nil && model.extras.lock.isLocked)
        }
    }
}

/// Writes a second of silence instead of listening.
final class FakeRecorder: Recorder {
    let file: URL
    var currentTime = 0.0, level = 0.6, isRunning = false, works = true
    init(_ file: URL) { self.file = file }
    func record() -> Bool { isRunning = works; return works }
    func pause() { isRunning = false }
    func stop() { isRunning = false; try! Tone.wave.write(to: file) }
}

extension VoiceMemos {
    /// Records into a folder of its own, and never asks macOS. Gives the recorders it makes.
    func pretend(in folder: URL) -> () -> [FakeRecorder] {
        var made: [FakeRecorder] = []
        self.folder = folder
        (ask, hasMicrophone, trash) = ({ true }, { true }, { try FileManager.default.removeItem(at: $0) })
        makeRecorder = { file, _ in
            // The clock is too coarse for a test.
            let recorder = FakeRecorder(file.deletingLastPathComponent().appending(path: "\(made.count).wav"))
            made.append(recorder)
            return recorder
        }
        return { made }
    }
}

@Suite struct VoiceMemoTests {
    func box() -> URL { FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())") }

    @Test func recordPauseResumeSavePlayDelete() async throws {
        let folder = box(); defer { try? FileManager.default.removeItem(at: folder) }
        let model = PlayerModel(), memos = model.extras.memos, recorders = memos.pretend(in: folder)
        model.open(.extra(.voiceMemos)); await memos.load()
        #expect(model.titles == ["Start Recording", "Quality"])
        model.press(.select)
        #expect(model.path.screen == .extra(.recording) && memos.state == .recording && recorders()[0].isRunning)
        model.press(.playPause); #expect(memos.state == .paused && !recorders()[0].isRunning && model.titles == ["Resume", "Stop and Save"])
        model.press(.select); #expect(memos.state == .recording && recorders()[0].isRunning)
        model.press(.menu); #expect(memos.state == .recording && model.titles.first == "Recording")  // goes on elsewhere
        model.press(.select); try model.choose("Stop and Save")
        #expect(model.path.screen == .extra(.voiceMemos) && memos.memos.count == 1 && model.titles.count == 3 && model.rows[2].detail == "0:01")
        guard case .files(let songs) = model.rows[2].plays else { Issue.record("not playable"); return }
        #expect(songs.map { ($0.path as NSString).lastPathComponent } == ["0.wav"])
        model.move(to: 2); model.press(.select)
        #expect(model.titles == ["Play", "Show in Finder", "Delete"])
        try model.choose("Delete")
        #expect(memos.memos.isEmpty && model.path.screen == .extra(.voiceMemos) && model.path.selected == 1)
    }
    @Test func aLongRecordingGoesOnInANewMemo() async {
        let folder = box(); defer { try? FileManager.default.removeItem(at: folder) }
        let memos = VoiceMemos(), recorders = memos.pretend(in: folder)
        await memos.load(); memos.start()
        recorders()[0].currentTime = 7199; memos.goOnInANewMemo(); #expect(recorders().count == 1)
        recorders()[0].currentTime = 7200; memos.goOnInANewMemo()
        #expect(recorders().count == 2 && !recorders()[0].isRunning && recorders()[1].isRunning && memos.memos.count == 1 && memos.state == .recording)
        memos.save(); #expect(memos.memos.count == 2)
    }
    @Test func aRefusalIsExplainedAndKeepsTheMemos() async throws {
        let folder = box(); defer { try? FileManager.default.removeItem(at: folder) }
        let model = PlayerModel(), memos = model.extras.memos
        _ = memos.pretend(in: folder)
        await memos.load(); memos.start(); memos.save()
        memos.ask = { false }
        model.open(.extra(.voiceMemos)); await memos.load()
        #expect(model.rows.count == 1 && model.note?.contains("System Settings") == true)
        (memos.ask, memos.hasMicrophone) = ({ true }, { false })
        await memos.load(); #expect(model.rows.count == 1 && model.note == "Connect a microphone to record.")
    }
    @Test func aMicrophoneThatFailsSaysSo() async {
        let memos = VoiceMemos(); var problem: String?
        _ = memos.pretend(in: box())
        memos.onProblem = { problem = $0 }
        memos.makeRecorder = { file, _ in let recorder = FakeRecorder(file); recorder.works = false; return recorder }
        memos.start()
        #expect(memos.state == .idle && problem != nil)
        try? FileManager.default.removeItem(at: memos.folder)
    }
    @Test func aMemoDoesntLeadOnIntoTheLibrary() {
        func song(_ title: String, _ album: String) -> Track { Track(path: "/\(title)", modified: 0, title: title, artist: "", album: album, number: 0, duration: 1) }
        let library = Album.all(in: [song("a", "A"), song("b", "B")])
        #expect(PlayQueue([song("memo", "Voice Memos")], shuffle: .albums, albums: library)?.tracks.count == 1)
    }
}

@Suite struct ResetTests {
    /// Every key the app saves something under, read from its source.
    func savedKeys() throws -> Set<String> {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Sources/Jogwheel").standardized
        var keys: Set<String> = Set([FileKind.videos, .photos, .notes].map { "\($0)Folder" })  // as FileLibrary names them
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "swift" {
            // Animations have a forKey too.
            let text = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").filter { $0.contains("UserDefaults") || !$0.contains("forKey") }.joined(separator: "\n")
            // Only these two save under a name they are given. The names are where they are called.
            if file.lastPathComponent != "PickedFolders.swift" && file.lastPathComponent != "Extras.swift" { #expect(text.firstMatch(of: /UserDefaults.*forKey: \w/) == nil, "\(file.lastPathComponent) hides a key") }
            for match in text.matches(of: /forKey: "(\w+)"|PickedFolders\(key: "(\w+)"|Saved\.(?:load|save)\((?:\w+, )?"(\w+)"|AppStorage\("(\w+)"/) { keys.insert(String(match.1 ?? match.2 ?? match.3 ?? match.4 ?? "")) }
        }
        return keys
    }

    /// Fails when someone adds a setting without deciding what Reset Settings does with it.
    @Test func noSettingIsForgotten() throws {
        let keys = try savedKeys()
        #expect(keys.count > 15 && ResetSettings.keys.isDisjoint(with: ResetSettings.kept))
        #expect(keys.subtracting(ResetSettings.keys).subtracting(ResetSettings.kept).isEmpty, "Add these to ResetSettings")
    }
    @Test func everySettingGoesBackAndTheRestStays() throws {
        let defaults = UserDefaults.standard, all = ResetSettings.keys.union(ResetSettings.kept), before = all.map { ($0, defaults.object(forKey: $0)) }
        defer { for (key, value) in before { defaults.set(value, forKey: key) } }
        all.forEach(defaults.removeObject)
        func settings(_ model: PlayerModel) -> [String] {
            ["\(model.choice)", "\(model.player.id)", "\(model.colors)", "\(model.keepOnTop)", "\(model.clicks)", "\(model.typeface)", "\(model.mainMenu.map(\.rawValue).sorted())", "\(model.files.shuffle)", "\(model.files.repeatMode)",
             "\(model.extras.clocks.hour24)", "\(model.extras.clocks.inTitle)", "\(model.extras.memos.isHighQuality)",
             "\(model.musicMenu.map(\.rawValue).sorted())", "\(model.files.equalizer)", "\(model.files.volumeLimit)", "\(model.files.soundCheck)", "\(model.files.bookSpeed)", "\(model.backlight.brightness)", "\(model.backlight.time)",
             "\(model.media.video.fitsToScreen)", "\(model.media.show.time)", "\(model.media.show.repeats)", "\(model.media.show.shuffles)", "\(model.media.show.transition)", "\(model.media.show.music)", "\(model.previewPanel)"]
        }
        let model = PlayerModel(), fresh = settings(model)
        #expect(fresh.count == ResetSettings.keys.subtracting(["mainMenuOffered"]).count)  // which is part of mainMenu
        model.player = .test
        (model.choice, model.color, model.keepOnTop, model.clicks, model.typeface, model.mainMenu) = (.files, Player.test.color("black"), false, false, .helvetica, [.settings, .music])
        (model.files.shuffle, model.files.repeatMode) = (.songs, .one)
        model.previewPanel = false
        model.extras.clocks.hour24.toggle(); model.extras.clocks.inTitle = true; model.extras.memos.isHighQuality = false
        (model.musicMenu, model.files.equalizer, model.files.volumeLimit, model.files.soundCheck, model.files.bookSpeed) = ([.songs], .rock, 90, true, .faster)
        (model.backlight.brightness, model.backlight.time, model.media.video.fitsToScreen) = (50, 60, true)
        (model.media.show.time, model.media.show.repeats, model.media.show.shuffles, model.media.show.transition, model.media.show.music) = (10, true, true, .zoom, .off)
        #expect(zip(fresh, settings(model)).allSatisfy { $0 != $1 } && ResetSettings.keys.allSatisfy { defaults.object(forKey: $0) != nil })
        model.extras.clocks.zones = ["Asia/Tokyo"]
        (model.files.ratings, model.files.bookPlaces) = (["song": 4], ["book": 300])
        for folder in ["folders", "videosFolder", "photosFolder", "notesFolder"] { defaults.set([Data([1])], forKey: folder) }
        defaults.set("id", forKey: "spotifyClientID"); defaults.set(true, forKey: "spotifyConnected")

        model.open(.settings); try model.choose("Reset Settings")
        #expect(model.titles == ["Cancel", "Reset"])  // so that one press too many does nothing
        model.press(.select); #expect(model.path.screen == .settings && model.color.id == "black")
        try model.choose("Reset Settings"); try model.choose("Reset")
        #expect(settings(model) == fresh && settings(PlayerModel()) == fresh && ResetSettings.keys.allSatisfy { defaults.object(forKey: $0) == nil })
        #expect(["folders", "videosFolder", "photosFolder", "notesFolder"].allSatisfy { defaults.array(forKey: $0)?.count == 1 })
        #expect(PlayerModel().files.ratings == ["song": 4] && PlayerModel().files.bookPlaces == ["book": 300])
        #expect(defaults.string(forKey: "spotifyClientID") == "id" && defaults.bool(forKey: "spotifyConnected") && model.extras.clocks.zones == ["Asia/Tokyo"])
        #expect(model.path.screen == .settings)
    }
}
