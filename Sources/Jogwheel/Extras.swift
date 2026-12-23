import SwiftUI

// The Extras menu, after pages 41 to 46 of Apple's guide. Every part has a file of its own; this one connects them to the menus and the screen.

nonisolated enum Extra: Hashable, Sendable {
    case menu, dateAndTime, reset
    /// A clock is named by its time zone; the Mac's own is empty.
    case clocks, clock(String), regions, cities(String)
    case alarms, alarm(UUID), alarmDate(UUID), alarmTime(UUID), alarmRepeat(UUID), alarmSound(UUID), alarmTones(UUID), alarmLabel(UUID), sleepTimer
    case calendars, month, day(Date), event(CalendarSource.Event)
    case screenLock, combination(ScreenLock.Step)
    case stopwatch, timer, log(UUID), logMenu(UUID)
    case voiceMemos, recording, memo(URL)
    case games, solitaire, solitaireMenu, rebound, quiz

    var title: String {
        switch self {
        case .menu: "Extras"
        case .dateAndTime: "Date & Time"
        case .reset: "Reset Settings"
        case .clocks: "Clocks"
        case .clock(let zone): Cities.name(zone)
        case .regions: "Region"
        case .cities(let region): region
        case .alarms: "Alarms"
        case .alarm: "Alarm"
        case .alarmDate: "Date"
        case .alarmTime: "Time"
        case .alarmRepeat: "Repeat"
        case .alarmSound: "Sound"
        case .alarmTones: "Tones"
        case .alarmLabel: "Label"
        case .sleepTimer: "Sleep Timer"
        case .calendars, .month: "Calendars"
        case .day(let date): Clocks.day(date)
        case .event: "Event"
        case .screenLock: "Screen Lock"
        case .combination(let step): step.title
        case .stopwatch, .timer: "Stopwatch"
        case .log: "Log"
        case .logMenu: "Stopwatch"
        case .voiceMemos, .recording: "Voice Memos"
        case .memo: "Voice Memo"
        case .games: "Games"
        case .solitaire, .solitaireMenu: "Solitaire"
        case .rebound: "Rebound"
        case .quiz: "Song Quiz"
        }
    }

    var fits: Int {
        switch self {
        case .clocks, .quiz: 4
        default: 8
        }
    }

    /// Here Next and Previous do something else than move through a song, also when they are kept down.
    var usesSides: Bool {
        switch self {
        case .alarmDate, .alarmTime, .month, .combination, .solitaire, .rebound, .quiz: true
        default: false
        }
    }
}

final class Extras {
    let clocks = Clocks()
    let alarms = Alarms()
    let calendars = Calendars()
    let lock = ScreenLock()
    let stopwatch = Stopwatch()
    let memos = VoiceMemos()
    let games = Games()

    /// The screen mustn't go dark now.
    var needsLight: Bool { alarms.ringing != nil || games.rebound.state == .playing || games.quiz.question != nil }
    /// True while ExtraCover hides the screen.
    var isCovering: Bool { coverTitle != nil }
    var coverTitle: String? { alarms.ringing != nil ? "Alarm" : lock.isLocked ? (lock.isEntering ? ScreenLock.Step.unlock.title : "Screen Lock") : nil }
}

extension MainItem {
    /// In the order of the original's Extras menu.
    nonisolated static let ofExtras = [clocks, calendars, alarms, games, notes, screenLock, stopwatch, voiceMemos]
}

extension PlayerModel {
    func openExtra(_ item: MainItem) {
        switch item {
        case .clocks: open(.extra(.clocks))
        case .alarms: open(.extra(.alarms))
        case .calendars: openCalendars()
        case .games: open(.extra(.games))
        case .notes: open(.media(.notes([]))); media.notes.refresh()
        case .screenLock: openScreenLock()
        case .stopwatch: openStopwatch()
        case .voiceMemos: openVoiceMemos()
        default: open(.extra(.menu))
        }
    }

    func rows(for extra: Extra) -> [Row] {
        switch extra {
        case .menu: MainItem.ofExtras.map(row)
        case .reset: resetRows()
        case .dateAndTime, .clocks, .clock, .regions, .cities: clockRows(for: extra)
        case .stopwatch, .log, .logMenu: stopwatchRows(for: extra)
        case .calendars, .day: calendarRows(for: extra)
        case .screenLock: lockRows()
        case .voiceMemos, .recording, .memo: memoRows(for: extra)
        case .alarmDate, .alarmTime, .timer, .month, .event, .combination, .solitaire, .rebound: []
        case .games, .solitaireMenu: gameRows(for: extra)
        case .quiz: quizRows()
        default: alarmRows(for: extra)
        }
    }

    func note(for extra: Extra) -> String? {
        switch extra {
        case .dateAndTime: "The date, time and time zone come from your Mac."
        case .reset: "Your folders, playlists, ratings, places in audiobooks and Spotify login stay, and so does what you saved in Extras."
        case .calendars, .day: calendarNote(for: extra)
        case .voiceMemos: memoNote()
        case .quiz where extras.games.quiz.question == nil && !extras.games.quiz.isOver: "The quiz is about your own songs, and needs at least four. Add some in the Music menu."
        default: alarmNote(for: extra)
        }
    }

    /// The buttons and the wheel, on screens that are more than a list. These say whether they took it.
    func extraTakes(_ button: WheelButton) -> Bool {
        guard case .extra(let extra) = path.screen else { return false }
        switch extra {
        case .alarmDate: return dateWheelTakes(button, isTime: false)
        case .alarmTime: return dateWheelTakes(button, isTime: true)
        case .timer: return timerTakes(button)
        case .month: return monthTakes(button)
        case .recording: return recordingTakes(button)
        case .solitaire: return solitaireTakes(button)
        case .rebound: return reboundTakes(button)
        case .quiz: return button == .playPause || button == .next || button == .previous  // music would get in the way
        case .combination(let step): return combinationTakes(button, step)
        default: return false
        }
    }
    /// While something covers the screen, the wheel reaches only the digits of the lock. Nil if nothing does.
    func coverTurns(_ steps: Int) -> Bool? { extras.alarms.ringing != nil ? false : lockTurns(steps) }
    /// Says whether anything moved, or nil where the wheel moves through a list.
    func extraTurns(_ steps: Int) -> Bool? {
        guard case .extra(let extra) = path.screen else { return nil }
        switch extra {
        case .alarmDate(let id): return dateWheelTurns(steps, id, isTime: false)
        case .alarmTime(let id): return dateWheelTurns(steps, id, isTime: true)
        case .month: extras.calendars.move(.day, by: steps); return true
        case .combination: extras.lock.turn(steps); return true
        case .solitaire: return extras.games.solitaire.turn(steps)
        case .rebound: extras.games.rebound.turn(steps); return false  // a paddle doesn't click
        default: return nil
        }
    }

    /// A row that shows whether something is picked.
    func choice(_ title: String, _ isPicked: Bool, _ action: @escaping () -> Void) -> Row { Row(title: title, detail: isPicked ? "✓" : "", action: action) }
    func toggle(_ title: String, _ isOn: Bool, _ action: @escaping () -> Void) -> Row { Row(title: title, detail: isOn ? "On" : "Off", action: action) }
    func link(_ title: String, to extra: Extra, detail: String = "") -> Row { Row(title: title, detail: detail, opens: true) { [self] in open(.extra(extra)) } }
}

/// The parts of Extras that are more than a list.
struct ExtraView: View {
    let model: PlayerModel, extra: Extra

    var body: some View {
        switch extra {
        case .clocks: ClocksView(model: model)
        case .alarmDate(let id): DateWheelView(model: model, id: id, isTime: false)
        case .alarmTime(let id): DateWheelView(model: model, id: id, isTime: true)
        case .timer: StopwatchView(model: model)
        case .month: MonthView(model: model)
        case .recording: RecordingView(model: model)
        case .solitaire: SolitaireView(model: model)
        case .rebound: ReboundView(model: model)
        case .quiz: SongQuizView(model: model)
        case .event(let event): EventView(model: model, event: event)
        case .combination(let step): CombinationView(model: model, step: step)
        default: MenuView(model: model)
        }
    }
}

/// What hides the screen until it is dealt with: an alarm that goes off, or the lock.
struct ExtraCover: View {
    let model: PlayerModel

    var body: some View {
        if let alarm = model.extras.alarms.ringing { RingingView(model: model, alarm: alarm).background(ScreenColor.background) }
        else if model.extras.lock.isLocked { LockedView(model: model).background(ScreenColor.background) }
    }
}

/// Things the user made, kept as JSON among the settings.
nonisolated enum Saved {
    static func load<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    static func save(_ value: some Encodable, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }
}
