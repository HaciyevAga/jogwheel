import AVFoundation
import Observation
import SwiftUI

/// One alarm (p. 42). Its time is what a clock on the wall shows, so 7:00 stays 7:00 when the Mac changes its time zone.
nonisolated struct Alarm: Codable, Hashable, Identifiable, Sendable {
    enum Repeats: String, Codable, CaseIterable, Sendable {
        case once = "Once", everyDay = "Every Day", weekdays = "Weekdays", weekends = "Weekends", everyWeek = "Every Week", everyMonth = "Every Month", everyYear = "Every Year"
        /// These need a date to count from.
        var needsDay: Bool { [.everyWeek, .everyMonth, .everyYear].contains(self) }
    }
    enum Sound: Codable, Hashable, Sendable {
        case tone(String), files(String), appleMusic(id: String, name: String), spotify(uri: String, name: String)
        var name: String { switch self { case .tone(let name), .files(let name), .appleMusic(_, let name), .spotify(_, let name): name } }
    }
    struct Day: Codable, Hashable, Sendable { var year, month, day: Int }

    var id = UUID()
    var isOn = true
    /// Without a day, the alarm goes off the next time it is this late.
    var day: Day?
    var hour: Int, minute: Int
    /// The clock it follows, one of those in Extras > Clocks. Empty is the Mac's.
    var zone = ""
    var repeats = Repeats.once
    var sound = Sound.tone(Tone.beep)
    var label = ""

    static let labels = ["", "Wake up", "Work", "Class", "Meeting", "Appointment", "Call", "Medicine", "Birthday"]

    private func calendar(_ home: Calendar) -> Calendar {
        var calendar = home
        if let zone = TimeZone(identifier: zone) { calendar.timeZone = zone }
        return calendar
    }

    /// When it goes off next, or nil if it is off or over.
    func next(after now: Date, in home: Calendar = Clocks.gregorian) -> Date? {
        guard isOn else { return nil }
        let calendar = calendar(home)
        var start = calendar.dateComponents([.year, .month, .day], from: now)
        if let day { (start.year, start.month, start.day) = (day.year, day.month, day.day) }
        (start.hour, start.minute) = (hour, minute)
        guard let first = calendar.date(from: start) else { return nil }
        if repeats == .once, day != nil { return first > now ? first : nil }
        let (unit, size): (Calendar.Component, Int) = switch repeats {
        case .once, .everyDay, .weekdays, .weekends: (.day, 1)
        case .everyWeek: (.day, 7)
        case .everyMonth: (.month, 1)
        case .everyYear: (.year, 1)
        }
        // Counted from the first day each time, so that the 31st comes back after a short month.
        let passed = max(0, (calendar.dateComponents([unit], from: first, to: now).value(for: unit) ?? 0) / size)
        return (passed...passed + 8).lazy.compactMap { calendar.date(byAdding: unit, value: $0 * size, to: first) }.first {
            guard $0 > now else { return false }
            return switch repeats {
            case .weekdays: !calendar.isDateInWeekend($0)
            case .weekends: calendar.isDateInWeekend($0)
            default: true
            }
        }
    }

    /// The day the wheel starts from, and what Date shows.
    func shownDay(now: Date, in home: Calendar = Clocks.gregorian) -> Day {
        if let day { return day }
        var copy = self
        copy.isOn = true
        let parts = calendar(home).dateComponents([.year, .month, .day], from: copy.next(after: now, in: home) ?? now)
        return Day(year: parts.year!, month: parts.month!, day: parts.day!)
    }
}

/// The sounds an alarm can make by itself. The beep is made here; the others are the Mac's own.
nonisolated enum Tone {
    static let beep = "Beep"
    static let names = [beep, "Glass", "Hero", "Ping", "Purr", "Submarine"]

    static func player(_ name: String) -> AVAudioPlayer? {
        let own = URL(filePath: "/System/Library/Sounds/\(name).aiff")
        return (name == beep ? nil : try? AVAudioPlayer(contentsOf: own)) ?? (try? AVAudioPlayer(data: wave))
    }

    /// Three beeps and a rest, one second long, as a WAV file.
    static let wave: Data = {
        let rate = 22_050
        let samples = (0..<rate).map { i -> Int16 in
            let time = Double(i) / Double(rate), beat = time.truncatingRemainder(dividingBy: 0.2)
            guard time < 0.6, beat < 0.12 else { return 0 }
            return Int16(20_000 * sin(2 * .pi * 1900 * time) * min(1, beat / 0.004, (0.12 - beat) / 0.004))
        }
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add<T: FixedWidthInteger>(_ number: T) { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + samples.count * 2)); add("WAVEfmt "); add(UInt32(16)); add(UInt16(1)); add(UInt16(1))
        add(UInt32(rate)); add(UInt32(rate * 2)); add(UInt16(2)); add(UInt16(16)); add("data"); add(UInt32(samples.count * 2))
        samples.forEach { add($0) }
        return data
    }()
}

/// Watches the time for the alarms and the sleep timer. Works only while Jogwheel is open and the Mac is awake.
@Observable final class Alarms {
    var list: [Alarm] = Saved.load("alarms") ?? [] {
        didSet { Saved.save(list, "alarms"); checked = .now; arm() }
    }
    /// The sleep timer.
    var sleepsAt: Date? { didSet { arm() } }
    /// The alarm that is going off.
    private(set) var ringing: Alarm?
    /// Which part of the date or time the wheel changes.
    fileprivate(set) var field = 0

    /// Starts an alarm's playlist.
    @ObservationIgnored var onPlaylist: (Alarm.Sound) -> Void = { _ in }
    @ObservationIgnored var onRing: (Alarm) -> Void = { _ in }
    @ObservationIgnored var onSleep: () -> Void = {}
    @ObservationIgnored var onMissed: (Alarm, Date) -> Void = { _, _ in }
    /// Alarms up to here have had their turn. Kept, so that one the app slept through can be mentioned.
    @ObservationIgnored private var checked = UserDefaults.standard.object(forKey: "alarmsChecked") as? Date ?? .now {
        didSet { UserDefaults.standard.set(checked, forKey: "alarmsChecked") }
    }
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var awake: (any NSObjectProtocol)?
    @ObservationIgnored private(set) var player: AVAudioPlayer?
    @ObservationIgnored private var ringLimit: Task<Void, Never>?
    @ObservationIgnored private var isStarted = false

    func start() {
        isStarted = true
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification), (.default, .NSSystemClockDidChange), (.default, .NSSystemTimeZoneDidChange)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        }
        check()
    }
    func stop() { isStarted = false; arm(); silence() }

    /// Sets one timer, for whatever comes first.
    private func arm() {
        timer?.invalidate()
        timer = nil
        let next = isStarted ? (list.compactMap { $0.next(after: checked) } + [sleepsAt].compactMap(\.self)).min() : nil
        if let next {
            let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
            // Or macOS would put a hidden app to sleep and wake it late. The Mac itself may still sleep.
            if awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "An alarm is set") }
        } else if let awake { ProcessInfo.processInfo.endActivity(awake); self.awake = nil }
    }

    func check(at now: Date = .now) {
        if let sleepsAt, sleepsAt <= now { self.sleepsAt = nil; onSleep() }
        let due = list.compactMap { alarm in alarm.next(after: checked).flatMap { $0 <= now ? (alarm, $0) : nil } }
        // One that doesn't repeat is over once it has gone off.
        if !due.isEmpty { list = list.map { alarm in var alarm = alarm; if alarm.repeats == .once, due.contains(where: { $0.0.id == alarm.id }) { alarm.isOn = false }; return alarm } }
        checked = now
        arm()
        for (alarm, time) in due {
            // The Mac slept, or Jogwheel was closed. An old alarm would only startle.
            if now.timeIntervalSince(time) > 300 { onMissed(alarm, time) } else { ring(alarm) }
        }
    }

    func ring(_ alarm: Alarm) {
        silence()
        ringing = alarm
        onRing(alarm)
        if case .tone(let name) = alarm.sound { sound(name) } else { onPlaylist(alarm.sound) }
        ringLimit = Task { try? await Task.sleep(for: .seconds(600)); if !Task.isCancelled { silence() } }
    }
    /// Also the way out when a playlist won't start.
    func sound(_ tone: String, once: Bool = false) {
        player?.stop()
        player = Tone.player(tone)
        player?.numberOfLoops = once ? 0 : -1
        player?.play()
    }
    func silence() {
        ringing = nil
        player?.stop()
        player = nil
        ringLimit?.cancel()
    }

    subscript(id: UUID) -> Alarm? {
        get { list.first { $0.id == id } }
        set { if let i = list.firstIndex(where: { $0.id == id }) { if let newValue { if list[i] != newValue { list[i] = newValue } } else { list.remove(at: i) } } }
    }
}

// MARK: Setting the date and time with the wheel

/// What the wheel can change on the Date and Time screens.
nonisolated enum DatePart: Sendable {
    case month, day, year, hour, minute, half

    private static let months: [String] = { var calendar = Calendar(identifier: .gregorian); calendar.locale = Clocks.locale; return calendar.shortMonthSymbols }()

    static func parts(ofTime: Bool, hour24: Bool) -> [DatePart] { ofTime ? (hour24 ? [.hour, .minute] : [.hour, .minute, .half]) : [.month, .day, .year] }

    func text(_ alarm: Alarm, _ day: Alarm.Day, hour24: Bool) -> String {
        switch self {
        case .month: Self.months[day.month - 1]
        case .day: "\(day.day)"
        case .year: "\(day.year)"
        case .hour: hour24 ? "\(alarm.hour)" : "\((alarm.hour + 11) % 12 + 1)"
        case .minute: String(format: "%02d", alarm.minute)
        case .half: alarm.hour < 12 ? "AM" : "PM"
        }
    }

    /// Every part goes round by itself and leaves the others alone, except a day the new month doesn't have.
    func turn(_ alarm: Alarm, by steps: Int, now: Date) -> Alarm {
        func around(_ value: Int, _ count: Int, from first: Int = 0) -> Int { ((value - first + steps) % count + count) % count + first }
        func days(_ day: Alarm.Day) -> Int {
            let calendar = Calendar(identifier: .gregorian)
            return calendar.range(of: .day, in: .month, for: calendar.date(from: DateComponents(year: day.year, month: day.month))!)!.count
        }
        var alarm = alarm, day = alarm.shownDay(now: now)
        switch self {
        case .hour: alarm.hour = around(alarm.hour, 24)
        case .minute: alarm.minute = around(alarm.minute, 60)
        case .half: if steps % 2 != 0 { alarm.hour = (alarm.hour + 12) % 24 }
        case .month: day.month = around(day.month, 12, from: 1)
        case .day: day.day = around(day.day, days(day), from: 1)
        case .year: let first = Clocks.gregorian.component(.year, from: now); day.year = max(first, min(first + 20, day.year + steps))
        }
        if [.month, .day, .year].contains(self) { day.day = min(day.day, days(day)); alarm.day = day }
        return alarm
    }
}

struct DateWheelView: View {
    let model: PlayerModel, id: UUID, isTime: Bool

    var body: some View {
        if let alarm = model.extras.alarms[id] {
            let hour24 = model.extras.clocks.hour24, day = alarm.shownDay(now: .now)
            VStack(spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(Array(DatePart.parts(ofTime: isTime, hour24: hour24).enumerated()), id: \.offset) { i, part in
                        DigitBox(model: model, text: part.text(alarm, day, hour24: hour24), width: part == .year ? 54 : 44, isOn: model.extras.alarms.field == i)
                    }
                }
                model.label(note(alarm), 11).foregroundStyle(ScreenColor.quietText).multilineTextAlignment(.center).padding(.horizontal, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func note(_ alarm: Alarm) -> String {
        var on = alarm
        on.isOn = true
        guard let next = on.next(after: .now) else { return "This time has passed." }
        return "Goes off \(Clocks.day(next)) at \(model.extras.clocks.time(next))" + (alarm.zone.isEmpty ? "" : " here")
    }
}

/// One thing the wheel sets, with arrows while it does.
struct DigitBox: View {
    let model: PlayerModel, text: String, width: Double, isOn: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: "arrowtriangle.up.fill").opacity(isOn ? 1 : 0)
            model.label(text, 15).foregroundStyle(isOn ? .white : .black)
                .frame(width: width, height: 26)
                .background { if isOn { RowHighlight() } else { glass(ScreenColor.bar) } }
                .border(ScreenColor.barLine, width: 0.5)
            Image(systemName: "arrowtriangle.down.fill").opacity(isOn ? 1 : 0)
        }
        .font(.system(size: 7)).foregroundStyle(ScreenColor.quietText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Covers whatever the screen shows while an alarm goes off.
struct RingingView: View {
    let model: PlayerModel, alarm: Alarm

    var body: some View {
        TimelineView(.everyMinute) { now in
            VStack(spacing: 6) {
                Image(systemName: "alarm.fill").font(.system(size: 34)).foregroundStyle(LinearGradient(colors: ScreenColor.highlight, startPoint: .top, endPoint: .bottom))
                model.label(model.extras.clocks.time(now.date), 22)
                model.label(alarm.label.isEmpty ? "Alarm" : alarm.label, 14)
                model.label(model.isPlaylist(alarm.sound) ? "Press Play to stop, or another button to keep listening." : "Press any button to stop.", 11)
                    .foregroundStyle(ScreenColor.quietText).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(.rect)
        .onTapGesture { model.press(.select) }
    }
}

// MARK: Menus

extension PlayerModel {
    func isPlaylist(_ sound: Alarm.Sound) -> Bool { if case .tone = sound { false } else { true } }

    /// Every playlist that Play could start, from every service.
    private var alarmPlaylists: [(name: String, detail: String, sound: Alarm.Sound)] {
        playlistRows.compactMap { row in
            switch row.plays {
            case .files: (row.title, row.detail, .files(row.title))
            case .appleMusic(let id): (row.title, row.detail, .appleMusic(id: id, name: row.title))
            case .spotify(let uri): (row.title, row.detail, .spotify(uri: uri, name: row.title))
            case nil: nil
            }
        }
    }

    func connectAlarms() {
        let alarms = extras.alarms
        alarms.onRing = { [weak self] alarm in
            guard let self else { return }
            pausePlaying()
            popup = nil
            // It must be seen, even if the player is switched off.
            _ = backlight.wakes()
            backlight.light()
            onAlarm()
            AccessibilityNotification.Announcement("Alarm. \(alarm.label)").post()
        }
        // As on the iPod, the player switches itself off. But it doesn't cut off a recording.
        alarms.onSleep = { [weak self] in if self?.extras.memos.state != .idle || self?.media.camera.state != .idle { self?.pausePlaying() } else { self?.switchOff() } }
        alarms.onMissed = { [weak self, clocks = extras.clocks] alarm, time in
            self?.show("Missed alarm\(alarm.label.isEmpty ? "" : ": \(alarm.label)"), \(Clocks.day(time)) at \(clocks.time(time)). Jogwheel was closed or the Mac asleep.")
        }
        alarms.onPlaylist = { [weak self] sound in
            guard let self else { return }
            // Music that waited for a video or slideshow doesn't come back after this.
            (media.musicWaits, media.show.musicWaits) = (false, false)
            switch sound {
            // Without it, the check below rings instead: On-The-Go may be empty by now, or a playlist deleted.
            case .files(let name): if let list = ownPlaylists.first(where: { $0.title == name })?.plays { play(list) } else { return alarms.sound(Tone.beep) }
            case .appleMusic(let id, _): play(.appleMusic(id))
            case .spotify(let uri, _): play(.spotify(uri))
            case .tone: break
            }
            // An alarm must be heard, whatever happened to its playlist.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if let self, let alarm = alarms.ringing, alarm.sound == sound, nowPlaying?.isPlaying != true { alarms.sound(Tone.beep) }
            }
        }
    }

    /// Any button ends an alarm, even with Hold on or the screen locked. One with a playlist goes on playing, unless that button is Play.
    func stopsAlarm(_ button: WheelButton) -> Bool {
        guard let alarm = extras.alarms.ringing else { return false }
        extras.alarms.silence()
        backlight.light()
        if button == .playPause, isPlaylist(alarm.sound) { pausePlaying() }
        return true
    }

    /// The Date and Time screens take the centre button. It moves on to the next value, and leaves after the last.
    func dateWheelTakes(_ button: WheelButton, isTime: Bool) -> Bool {
        let last = DatePart.parts(ofTime: isTime, hour24: extras.clocks.hour24).count - 1
        switch button {
        case .select: if extras.alarms.field < last { extras.alarms.field += 1 } else { press(.menu) }
        case .next: extras.alarms.field = min(last, extras.alarms.field + 1)
        case .previous: extras.alarms.field = max(0, extras.alarms.field - 1)
        default: return false
        }
        return true
    }
    func dateWheelTurns(_ steps: Int, _ id: UUID, isTime: Bool) -> Bool {
        let parts = DatePart.parts(ofTime: isTime, hour24: extras.clocks.hour24)
        guard let alarm = extras.alarms[id] else { return false }
        let turned = parts[min(extras.alarms.field, parts.count - 1)].turn(alarm, by: steps, now: .now)
        extras.alarms[id] = turned
        return turned != alarm
    }

    func alarmRows(for extra: Extra) -> [Row] {
        let alarms = extras.alarms, clocks = extras.clocks
        func change(_ id: UUID, _ edit: @escaping (inout Alarm) -> Void) { if var alarm = alarms[id] { edit(&alarm); alarms[id] = alarm } }
        switch extra {
        case .alarms:
            let create = Row(title: "Create Alarm", opens: true) { [self] in
                let alarm = Alarm(hour: (Clocks.gregorian.component(.hour, from: .now) + 1) % 24, minute: 0)
                alarms.list.append(alarm)
                open(.extra(.alarm(alarm.id)))
            }
            return [create, link("Sleep Timer", to: .sleepTimer, detail: alarms.sleepsAt.map { "until \(clocks.time($0))" } ?? "Off")] + alarms.list.map { alarm in
                let time = Clocks.time(on: alarm, hour24: clocks.hour24)
                return link(alarm.label.isEmpty ? time : "\(time) \(alarm.label)", to: .alarm(alarm.id), detail: alarm.isOn ? "On" : "Off")
            }
        case .sleepTimer:
            return [choice("Off", alarms.sleepsAt == nil) { [self] in alarms.sleepsAt = nil; press(.menu) }] + [15, 30, 60, 90, 120].map { minutes in
                Row(title: "\(minutes) Minutes") { [self] in alarms.sleepsAt = .now + Double(minutes) * 60; press(.menu) }
            }
        case .alarm(let id):
            guard let alarm = alarms[id] else { return [] }
            func edit(_ title: String, _ screen: Extra, _ detail: String) -> Row { Row(title: title, detail: detail, opens: true) { [self] in alarms.field = 0; open(.extra(screen)) } }
            let day = alarm.shownDay(now: .now), noon = Clocks.gregorian.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12))!
            // With clocks added in Extras, an alarm can follow any of them.
            let zones = [""] + clocks.zones
            let clock = zones.count == 1 && alarm.zone.isEmpty ? [] : [Row(title: "Clock", detail: alarm.zone.isEmpty ? "This Mac" : Cities.name(alarm.zone)) {
                change(id) { $0.zone = zones[((zones.firstIndex(of: $0.zone) ?? -1) + 1) % zones.count] }
            }]
            return [toggle("Alarm", alarm.isOn) { change(id) { alarm in
                        alarm.isOn.toggle()
                        // One that is over goes off at its next chance, not never.
                        if alarm.isOn, alarm.next(after: .now) == nil { alarm.day = nil }
                    } },
                    edit("Date", .alarmDate(id), Clocks.day(noon)), edit("Time", .alarmTime(id), Clocks.time(on: alarm, hour24: clocks.hour24))] + clock
                + [link("Repeat", to: .alarmRepeat(id), detail: alarm.repeats.rawValue),
                   Row(title: "Sound", detail: alarm.sound.name, opens: true) { [self] in
                       open(.extra(.alarmSound(id)))
                       Task { await loadAppleMusic() }
                       Task { await account.loadPlaylists() }
                   },
                   link("Label", to: .alarmLabel(id), detail: alarm.label.isEmpty ? "None" : alarm.label),
                   Row(title: "Delete") { [self] in back(to: .extra(.alarms)); alarms[id] = nil; move(to: path.selected) }]
        case .alarmRepeat(let id):
            return Alarm.Repeats.allCases.map { option in
                choice(option.rawValue, alarms[id]?.repeats == option) { [self] in
                    change(id) { alarm in
                        if option.needsDay { alarm.day = alarm.shownDay(now: .now) }
                        alarm.repeats = option
                    }
                    press(.menu)
                }
            }
        case .alarmSound(let id):
            let sound = alarms[id]?.sound
            return [link("Tones", to: .alarmTones(id), detail: sound.map { isPlaylist($0) ? "" : $0.name } ?? "")] + alarmPlaylists.map { list in
                Row(title: list.name, detail: list.sound == sound ? "✓" : list.detail) { [self] in change(id) { $0.sound = list.sound }; press(.menu) }
            }
        case .alarmTones(let id):
            return Tone.names.map { name in choice(name, alarms[id]?.sound == .tone(name)) { change(id) { $0.sound = .tone(name) }; alarms.sound(name, once: true) } }
        case .alarmLabel(let id):
            return Alarm.labels.map { label in choice(label.isEmpty ? "None" : label, alarms[id]?.label == label) { [self] in change(id) { $0.label = label }; press(.menu) } }
        default: return []
        }
    }

    func alarmNote(for extra: Extra) -> String? {
        switch extra {
        case .alarms where extras.alarms.list.isEmpty: "Alarms need Jogwheel open and your Mac awake."
        case .sleepTimer: extras.alarms.sleepsAt.map { "The music stops at \(extras.clocks.time($0))." } ?? "The music stops after this time."
        case .alarmSound where alarmPlaylists.isEmpty: "Add music, open Apple Music or connect Spotify to pick a playlist."
        case .alarm(let id): extras.alarms[id].flatMap { $0.isOn && $0.next(after: .now) == nil ? "This time has passed, so it won't go off." : nil }
        default: nil
        }
    }
}

extension Clocks {
    /// An alarm's time as its own clock shows it.
    nonisolated static func time(on alarm: Alarm, hour24: Bool) -> String {
        let utc = TimeZone(secondsFromGMT: 0)!
        return time(Date(timeIntervalSinceReferenceDate: Double(alarm.hour * 60 + alarm.minute) * 60), in: utc, hour24: hour24)
    }
}
