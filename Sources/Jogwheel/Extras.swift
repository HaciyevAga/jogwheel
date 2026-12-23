import SwiftUI

// The Extras menu, after pages 41 to 46 of Apple's guide. Every part has a file of its own; this one connects them to the menus and the screen.

nonisolated enum Extra: Hashable, Sendable {
    case menu, dateAndTime
    /// A clock is named by its time zone; the Mac's own is empty.
    case clocks, clock(String), regions, cities(String)

    var title: String {
        switch self {
        case .menu: "Extras"
        case .dateAndTime: "Date & Time"
        case .clocks: "Clocks"
        case .clock(let zone): Cities.name(zone)
        case .regions: "Region"
        case .cities(let region): region
        }
    }

    var fits: Int {
        switch self {
        case .clocks: 4
        default: 8
        }
    }
}

final class Extras {
    let clocks = Clocks()
}

extension MainItem {
    /// In the order of the original's Extras menu.
    nonisolated static let ofExtras = [clocks]
}

extension PlayerModel {
    func openExtra(_ item: MainItem) {
        switch item {
        case .clocks: open(.extra(.clocks))
        default: open(.extra(.menu))
        }
    }

    func rows(for extra: Extra) -> [Row] {
        switch extra {
        case .menu: MainItem.ofExtras.map(row)
        case .dateAndTime, .clocks, .clock, .regions, .cities: clockRows(for: extra)
        }
    }

    func note(for extra: Extra) -> String? {
        switch extra {
        case .dateAndTime: "The date, time and time zone come from your Mac."
        default: nil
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
        default: MenuView(model: model)
        }
    }
}

/// Things the user made, kept as JSON among the settings.
nonisolated enum Saved {
    static func load<T: Decodable>(_ key: String, as type: T.Type = T.self) -> T? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
    static func save(_ value: some Encodable, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(value), forKey: key) }
}

/// Behind the selected row.
struct RowHighlight: View {
    var body: some View {
        LinearGradient(colors: ScreenColor.highlight, startPoint: .top, endPoint: .bottom)
            .overlay(alignment: .top) { ScreenColor.highlightLines[0].frame(height: 0.5) }
            .overlay(alignment: .bottom) { ScreenColor.highlightLines[1].frame(height: 0.5) }
    }
}
