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
        try forgetting("mainMenu") {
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
