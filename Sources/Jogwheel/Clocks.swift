import Observation
import SwiftUI

/// Settings > Date & Time, and the clocks in Extras (p. 41). The time itself is the Mac's.
@Observable final class Clocks {
    /// The time zones the user added, in that order. The Mac's own clock always comes first and isn't in here.
    var zones = UserDefaults.standard.stringArray(forKey: "clocks") ?? [] {
        didSet { UserDefaults.standard.set(zones, forKey: "clocks") }
    }
    /// Like the Mac's own clock until the user changes it here.
    var hour24 = UserDefaults.standard.object(forKey: "hour24") as? Bool ?? Clocks.macUses24Hours {
        didSet { UserDefaults.standard.set(hour24, forKey: "hour24") }
    }
    var inTitle = UserDefaults.standard.bool(forKey: "timeInTitle") {
        didSet { UserDefaults.standard.set(inTitle, forKey: "timeInTitle") }
    }

    static var macUses24Hours: Bool { [.zeroToTwentyThree, .oneToTwentyFour].contains(Locale.current.hourCycle) }

    func time(_ date: Date, in zone: TimeZone = .autoupdatingCurrent) -> String { Self.time(date, in: zone, hour24: hour24) }

    /// The app is in English, so its times and dates are too.
    nonisolated static let locale = Locale(identifier: "en_US")
    nonisolated static func time(_ date: Date, in zone: TimeZone, hour24: Bool) -> String {
        let style = hour24
            ? Date.VerbatimFormatStyle(format: "\(hour: .defaultDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)", locale: locale, timeZone: zone, calendar: gregorian)
            : Date.VerbatimFormatStyle(format: "\(hour: .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)):\(minute: .twoDigits) \(dayPeriod: .standard(.abbreviated))", locale: locale, timeZone: zone, calendar: gregorian)
        return date.formatted(style)
    }
    /// "Wed, Dec 23, 2026"
    nonisolated static func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: locale, calendar: gregorian).weekday(.abbreviated).month(.abbreviated).day().year())
    }
    /// Whatever calendar the Mac shows, the wheel sets days, months and years of this one.
    nonisolated static var gregorian: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.locale = .current  // which days are the weekend, and which starts the week
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }

    /// The day in another time zone, seen from here.
    nonisolated static func dayWord(_ date: Date, in zone: TimeZone, from home: TimeZone = .autoupdatingCurrent) -> String {
        let ahead = Double(zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date))
        var calendar = gregorian
        calendar.timeZone = home
        return calendar.isDate(date, inSameDayAs: date + ahead) ? "Today" : ahead > 0 ? "Tomorrow" : "Yesterday"
    }
}

/// The world's time zones, which macOS names after cities.
nonisolated enum Cities {
    private static let regionNames = ["America": "Americas", "Atlantic": "Atlantic Ocean", "Indian": "Indian Ocean", "Pacific": "Pacific Ocean"]
    /// macOS lists some places under an old name, a few of them next to the new one.
    private static let renamed = ["Calcutta": "Kolkata", "Godthab": "Nuuk", "Katmandu": "Kathmandu", "Kiev": "Kyiv", "Ponape": "Pohnpei", "Rangoon": "Yangon", "Saigon": "Ho Chi Minh City",
                                  "Ho Chi Minh": "Ho Chi Minh City", "Truk": "Chuuk"]

    /// "Asia/Hong_Kong" is Hong Kong. Without a zone, the city is the Mac's.
    static func name(_ zone: String) -> String {
        let last = String((zone.isEmpty ? TimeZone.autoupdatingCurrent.identifier : zone).split(separator: "/").last ?? "").replacing("_", with: " ")
        return renamed[last] ?? last
    }

    static let regions: [(name: String, zones: [String])] = Dictionary(grouping: TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }) { String($0.prefix { $0 != "/" }) }
        .map { region, zones in
            var seen: Set<String> = []
            return (regionNames[region] ?? region, zones.sorted { name($0) < name($1) }.filter { seen.insert(name($0)).inserted })
        }
        .sorted { $0.name < $1.name }
}

extension PlayerModel {
    func clockRows(for extra: Extra) -> [Row] {
        let clocks = extras.clocks
        switch extra {
        case .dateAndTime:
            return [toggle("24 Hour Clock", clocks.hour24) { clocks.hour24.toggle() }, toggle("Time in Title", clocks.inTitle) { clocks.inTitle.toggle() }]
        case .clocks:
            return ([""] + clocks.zones).map { link(Cities.name($0), to: .clock($0)) }
        case .clock(let zone):
            let add = link("Add", to: .regions)
            return zone.isEmpty ? [add] : [add, Row(title: "Delete") { [self] in clocks.zones.removeAll { $0 == zone }; back(to: .extra(.clocks)) }]
        case .regions:
            return Cities.regions.map { link($0.name, to: .cities($0.name)) }
        case .cities(let region):
            return (Cities.regions.first { $0.name == region }?.zones ?? []).map { zone in
                Row(title: Cities.name(zone)) { [self] in
                    if !clocks.zones.contains(zone) { clocks.zones.append(zone) }
                    back(to: .extra(.clocks))
                    move(to: clocks.zones.firstIndex(of: zone)! + 1)
                }
            }
        default: return []
        }
    }
}

/// The menu's title. With Time in Title the time stands beside it, or in its place where the screen is split.
struct TitleText: View {
    let model: PlayerModel, title: String, isSplit: Bool

    var body: some View {
        let title = model.extras.coverTitle ?? title
        if model.extras.clocks.inTitle {
            TimelineView(.everyMinute) { now in
                HStack(spacing: 4) {
                    if !isSplit { model.label(title, 11).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
                    model.label(model.extras.clocks.time(now.date), 11).lineLimit(1).fixedSize().padding(.trailing, 2)
                    if isSplit { Spacer(minLength: 0) }
                }
            }
        } else { model.label(title, 11).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

struct ClocksView: View {
    let model: PlayerModel

    var body: some View {
        let zones = [""] + model.extras.clocks.zones, first = model.path.top(of: zones.count)
        TimelineView(.everyMinute) { now in
            VStack(spacing: 0) {
                ForEach(Array(zones.enumerated()).dropFirst(first).prefix(model.path.fits), id: \.element) { i, id in
                    let zone = TimeZone(identifier: id) ?? .autoupdatingCurrent, on = i == model.path.selected
                    HStack(spacing: model.layout.isTall ? 5 : 8) {
                        ClockFace(date: now.date, zone: zone).frame(width: model.layout.isTall ? 27 : 32, height: model.layout.isTall ? 27 : 32)
                        VStack(alignment: .leading, spacing: 0) {
                            model.label(Cities.name(id))
                            model.label(id.isEmpty ? "This Mac" : Clocks.dayWord(now.date, in: zone), 11, .regular).opacity(on ? 1 : 0.6)
                        }
                        .minimumScaleFactor(model.layout.isTall ? 0.8 : 1)
                        Spacer(minLength: 0)
                        model.label(model.extras.clocks.time(now.date, in: zone)).fixedSize()
                    }
                    .lineLimit(1)
                    .padding(.leading, 5).padding(.trailing, 7)
                    .frame(height: model.layout.coverHeight)
                    .foregroundStyle(on ? .white : .black)
                    .background { if on { RowHighlight() } else { Color.clear.overlay(alignment: .bottom) { ScreenColor.rowLine.frame(height: 0.5) } } }
                    .contentShape(.rect)
                    .onTapGesture { if !model.isLocked { model.move(to: i) }; model.press(.select) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }
}

/// White by day and black by night, as on the original.
struct ClockFace: View {
    let date: Date, zone: TimeZone

    var body: some View {
        var calendar = Clocks.gregorian
        calendar.timeZone = zone
        let hour = calendar.component(.hour, from: date), minutes = Double(calendar.component(.minute, from: date)), isDay = (6..<18).contains(hour), dark = ScreenColor.icon, edge = ScreenColor.quietText
        return Canvas { drawing, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2), radius = size.width / 2 - 1
            func line(_ turn: Double, from: Double, to: Double, _ width: Double) {
                let way = CGPoint(x: sin(turn * 2 * .pi), y: -cos(turn * 2 * .pi))
                var path = Path()
                path.move(to: CGPoint(x: middle.x + way.x * radius * from, y: middle.y + way.y * radius * from))
                path.addLine(to: CGPoint(x: middle.x + way.x * radius * to, y: middle.y + way.y * radius * to))
                drawing.stroke(path, with: .color(isDay ? dark : .white), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            let rim = Path(ellipseIn: CGRect(x: 1, y: 1, width: size.width - 2, height: size.height - 2))
            drawing.fill(rim, with: .color(isDay ? .white : dark))
            drawing.stroke(rim, with: .color(edge), lineWidth: 1.25)
            for mark in 0..<12 { line(Double(mark) / 12, from: mark % 3 == 0 ? 0.76 : 0.86, to: 0.9, 0.75) }
            line((Double(hour % 12) + minutes / 60) / 12, from: 0, to: 0.48, 2)
            line(minutes / 60, from: 0, to: 0.74, 1.25)
        }
        .accessibilityHidden(true)
    }
}
