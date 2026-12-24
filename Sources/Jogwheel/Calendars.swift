@preconcurrency import EventKit
import Observation
import SwiftUI

/// Where the calendars come from. Tests and pictures bring their own.
nonisolated struct CalendarSource: Sendable {
    enum Access: Sendable { case unknown, allowed, declined }
    struct List: Hashable, Sendable { var id: String, name: String }
    struct Event: Hashable, Sendable {
        var id: String, title: String, start: Date, end: Date
        var isAllDay = false, place = "", notes = "", calendar = ""

        func isOn(_ day: DateInterval) -> Bool { start < day.end && (end > day.start || start >= day.start) }
    }

    var access: @Sendable () -> Access
    var ask: @Sendable () async -> Bool
    var lists: @Sendable () async -> [List]
    /// The events between two dates, in one calendar or in all of them.
    var events: @Sendable (DateInterval, String?) async -> [Event]

    /// The Mac's Calendar app. Only ever read.
    static let mac: CalendarSource = {
        let reader = Reader()
        return CalendarSource(
            access: {
                switch EKEventStore.authorizationStatus(for: .event) {
                case .fullAccess: .allowed
                case .notDetermined: .unknown
                default: .declined
                }
            },
            // Without this text in its Info.plist, macOS would end the app for asking. Only the built app has it.
            ask: { Bundle.main.object(forInfoDictionaryKey: "NSCalendarsFullAccessUsageDescription") == nil ? false : await reader.ask() },
            lists: { await reader.lists() }, events: { await reader.events($0, in: $1) })
    }()

    private actor Reader {
        private lazy var store = EKEventStore()

        func ask() async -> Bool {
            let allowed = (try? await EKEventStore().requestFullAccessToEvents()) ?? false
            store = EKEventStore()  // one from before the answer stays empty
            return allowed
        }
        func lists() -> [List] {
            store.calendars(for: .event).map { List(id: $0.calendarIdentifier, name: $0.title) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        func events(_ time: DateInterval, in id: String?) -> [Event] {
            let calendars = id.map { id in store.calendars(for: .event).filter { $0.calendarIdentifier == id } }
            if calendars?.isEmpty == true { return [] }  // an empty list would mean all of them
            return store.events(matching: store.predicateForEvents(withStart: time.start, end: time.end, calendars: calendars)).map { event in
                // Repeating events share one identifier.
                Event(id: "\(event.calendarItemIdentifier) \(event.startDate.timeIntervalSince1970)", title: event.title ?? "", start: event.startDate, end: event.endDate, isAllDay: event.isAllDay,
                      place: event.location ?? "", notes: String((event.notes ?? "").prefix(1000)), calendar: event.calendar?.title ?? "")
            }
        }
    }
}

/// Extras > Calendars (p. 45): a month to turn through, the events of a day, and one event.
@Observable final class Calendars {
    @ObservationIgnored var source = CalendarSource.mac
    private(set) var access = CalendarSource.Access.unknown
    private(set) var lists: [CalendarSource.List] = []
    /// Everything in the month on the screen.
    private(set) var events: [CalendarSource.Event] = []
    private(set) var isLoading = false
    /// The day the wheel is on.
    private(set) var day = Date.now
    private var picked: String?
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var changes: (any NSObjectProtocol)?

    /// Asks for permission the first time.
    func load() async {
        access = source.access()
        if access == .unknown { access = await source.ask() ? .allowed : .declined }
        guard access == .allowed else { return }
        if changes == nil {
            changes = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in await self?.reload() } }
        }
        await reload()
    }
    private func reload() async {
        lists = await source.lists()
        await loadMonth()
    }

    func open(_ calendar: String?) async {
        picked = calendar
        day = .now
        events = []
        await loadMonth()
    }

    /// Moves by days or months. Reads the calendar again if that leaves the month.
    func move(_ unit: Calendar.Component, by steps: Int) {
        let before = month
        day = Clocks.gregorian.date(byAdding: unit, value: steps, to: day) ?? day
        if month != before { events = []; Task { await loadMonth() } }
    }

    private func loadMonth() async {
        visit += 1
        let mine = visit
        isLoading = true
        let found = await source.events(month, picked)
        // A slow answer mustn't fill a month turned to since.
        guard mine == visit else { return }
        events = found.sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.title) < ($1.isAllDay ? 0 : 1, $1.start, $1.title) }
        isLoading = false
    }

    var month: DateInterval { Clocks.gregorian.dateInterval(of: .month, for: day)! }

    static func wholeDay(_ date: Date) -> DateInterval { Clocks.gregorian.dateInterval(of: .day, for: date)! }
    func events(on date: Date) -> [CalendarSource.Event] { let day = Self.wholeDay(date); return events.filter { $0.isOn(day) } }

    /// The month as rows of seven, with gaps before its first day and after its last.
    static func weeks(of month: DateInterval, _ calendar: Calendar = Clocks.gregorian) -> [[Date?]] {
        let count = calendar.range(of: .day, in: .month, for: month.start)!.count
        let gap = (calendar.component(.weekday, from: month.start) - calendar.firstWeekday + 7) % 7
        let days = Array(repeating: nil, count: gap) + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month.start) }
        return stride(from: 0, to: days.count, by: 7).map { start in (start..<start + 7).map { days.indices.contains($0) ? days[$0] : nil } }
    }
}

struct MonthView: View {
    let model: PlayerModel
    private static let letters: [String] = { var calendar = Calendar(identifier: .gregorian); calendar.locale = Clocks.locale; return calendar.shortWeekdaySymbols }()

    var body: some View {
        let calendars = model.extras.calendars, calendar = Clocks.gregorian, weeks = Calendars.weeks(of: calendars.month), height = model.layout.isTall ? 32 : weeks.count > 5 ? 19.5 : 23.0
        VStack(spacing: 0) {
            model.label(calendars.month.start.formatted(Date.FormatStyle(locale: Clocks.locale, calendar: calendar).month(.wide).year())).frame(height: 18)
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    model.label(String(Self.letters[(calendar.firstWeekday - 1 + i) % 7].prefix(model.layout.isTall ? 2 : 3)), 9).foregroundStyle(ScreenColor.quietText).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 13)
            ForEach(Array(weeks.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { i in cell(week[i], height: height) }
                }
            }
        }
    }

    @ViewBuilder private func cell(_ date: Date?, height: Double) -> some View {
        if let date {
            let calendars = model.extras.calendars, calendar = Clocks.gregorian
            let on = calendar.isDate(date, inSameDayAs: calendars.day), isToday = calendar.isDateInToday(date), count = calendars.events(on: date).count
            model.label("\(calendar.component(.day, from: date))")
                .foregroundStyle(on ? .white : isToday ? model.player.screen.highlight[2] : .black)
                .frame(maxWidth: .infinity).frame(height: height)
                .overlay(alignment: .bottomTrailing) {
                    if count > 0 { Image(systemName: "flag.fill").font(.system(size: 6)).foregroundStyle(on ? .white : model.player.screen.highlight[2]).padding(2) }
                }
                .background { if on { RowHighlight() } }
                .overlay { Rectangle().strokeBorder(ScreenColor.rowLine, lineWidth: 0.5) }
                .contentShape(.rect)
                .onTapGesture {
                    if !model.isLocked { calendars.move(.day, by: calendar.dateComponents([.day], from: calendar.startOfDay(for: calendars.day), to: date).day ?? 0) }
                    model.press(.select)
                }
                .accessibilityElement()
                .accessibilityLabel("\(Clocks.day(date))\(count == 0 ? "" : count == 1 ? ", 1 event" : ", \(count) events")")
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        } else { Color.clear.frame(maxWidth: .infinity).frame(height: height) }
    }
}

struct EventView: View {
    let model: PlayerModel, event: CalendarSource.Event

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            model.label(event.title.isEmpty ? "Untitled" : event.title, 13).lineLimit(3)
            Group {
                model.label(model.extras.clocks.span(event), 11)
                if !event.place.isEmpty { model.label(event.place, 11).lineLimit(2) }
                if !event.calendar.isEmpty { model.label(event.calendar, 11).lineLimit(1) }
                // ponytail: notes are cut where the screen ends. Let the wheel scroll them if people keep long ones.
                if !event.notes.isEmpty { model.label(event.notes, 11, .regular).padding(.top, 3) }
            }
            .foregroundStyle(ScreenColor.quietText)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

extension Clocks {
    /// When an event is: "Wed, Dec 23, 2026, 3:00 PM to 4:30 PM".
    func span(_ event: CalendarSource.Event) -> String {
        // An event that takes all day ends at the last moment of it.
        let first = Self.day(event.start), last = Self.day(event.isAllDay ? max(event.start, event.end - 1) : event.end)
        if event.isAllDay { return first == last ? "\(first), all day" : "\(first) to \(last)" }
        return first == last ? "\(first), \(time(event.start))" + (event.end > event.start ? " to \(time(event.end))" : "") : "\(first), \(time(event.start)) to \(last), \(time(event.end))"
    }
    /// The same beside its title in a day's list.
    func brief(_ event: CalendarSource.Event, on date: Date) -> String {
        let day = Calendars.wholeDay(date)
        if event.isAllDay || event.start < day.start && event.end >= day.end { return "All day" }
        return event.start < day.start ? "until \(time(event.end))" : time(event.start)
    }
}

extension PlayerModel {
    func openCalendars() { open(.extra(.calendars)); Task { await extras.calendars.load() } }

    func monthTakes(_ button: WheelButton) -> Bool {
        switch button {
        case .select: open(.extra(.day(extras.calendars.day)))
        case .next: extras.calendars.move(.month, by: 1)
        case .previous: extras.calendars.move(.month, by: -1)
        default: return false
        }
        return true
    }

    func calendarRows(for extra: Extra) -> [Row] {
        let calendars = extras.calendars
        func list(_ name: String, _ id: String?) -> Row { Row(title: name, opens: true) { [self] in open(.extra(.month)); Task { await calendars.open(id) } } }
        switch extra {
        case .calendars: return calendars.access == .allowed ? [list("All Calendars", nil)] + calendars.lists.map { list($0.name, $0.id) } : []
        case .day(let date): return calendars.events(on: date).map { link($0.title.isEmpty ? "Untitled" : $0.title, to: .event($0), detail: extras.clocks.brief($0, on: date)) }
        default: return []
        }
    }

    func calendarNote(for extra: Extra) -> String? {
        switch (extra, extras.calendars.access) {
        case (.calendars, .unknown): "macOS asks whether Jogwheel may see your calendars. It only reads them."
        case (.calendars, .declined): "To see your calendars here, open System Settings, Privacy & Security, Calendars, and give Jogwheel full access."
        case (.day(let date), _) where extras.calendars.events(on: date).isEmpty: extras.calendars.isLoading ? "Loading…" : "No events."
        default: nil
        }
    }
}
