import Observation
import SwiftUI

/// The stopwatch (p. 42, 43). It runs on while other screens are open.
@Observable final class Stopwatch {
    nonisolated struct Session: Codable, Hashable, Identifiable, Sendable {
        var id = UUID()
        var started = Date.now
        /// Seconds up to the last stop.
        var total = 0.0
        /// The length of each lap that has ended.
        var laps: [Double] = []

        /// Every lap, with the one that was running when the watch stopped.
        var allLaps: [Double] {
            let rest = total - laps.reduce(0, +)
            return laps.isEmpty || rest < 0.05 ? laps : laps + [rest]
        }
    }

    /// Newest first. The first one is the current one, if there is one.
    private(set) var current: Session? = Saved.load("stopwatch") { didSet { Saved.save(current, "stopwatch") } }
    private(set) var sessions: [Session] = Saved.load("stopwatchSessions") ?? [] { didSet { Saved.save(sessions, "stopwatchSessions") } }
    /// When it was last started. Counts on while the Mac sleeps, and doesn't mind if its clock is changed.
    private var since: ContinuousClock.Instant?
    var isRunning: Bool { since != nil }

    func elapsed(at now: ContinuousClock.Instant = .now) -> Double { (current?.total ?? 0) + (since.map { ($0.duration(to: now)) / .seconds(1) } ?? 0) }
    func lap(at now: ContinuousClock.Instant = .now) -> Double { elapsed(at: now) - (current?.laps.reduce(0, +) ?? 0) }

    func startOrStop(at now: ContinuousClock.Instant = .now) {
        if since != nil {
            let total = elapsed(at: now)  // first, because it reads what the next line changes
            current?.total = total
            since = nil
        } else {
            if current == nil { current = Session() }
            since = now
        }
    }
    func recordLap(at now: ContinuousClock.Instant = .now) -> Bool {
        guard isRunning else { return false }
        let lap = lap(at: now)
        current?.laps.append(lap)
        return true
    }
    /// Puts the current session with the others.
    func startOver() {
        if isRunning { startOrStop() }
        if let current { sessions.insert(current, at: 0) }
        current = nil
    }
    func delete(_ id: UUID) {
        if current?.id == id { since = nil; current = nil } else { sessions.removeAll { $0.id == id } }
    }
    func deleteAll() { since = nil; current = nil; sessions = [] }
    /// Before the app quits, or the time since the last start would be lost.
    func stop() { if isRunning { startOrStop() } }

    subscript(id: UUID) -> Session? { current?.id == id ? current : sessions.first { $0.id == id } }

    /// "1:02:03.4"
    nonisolated static func text(_ seconds: Double) -> String {
        let tenths = Int(max(0, seconds) * 10 + 1e-6), s = tenths / 10
        return String(format: s >= 3600 ? "%d:%02d:%02d.%d" : "%2$02d:%3$02d.%4$d", s / 3600, s / 60 % 60, s % 60, tenths % 10)
    }
}

/// The running time, and the last laps below it.
struct StopwatchView: View {
    let model: PlayerModel

    var body: some View {
        let watch = model.extras.stopwatch
        TimelineView(.animation(minimumInterval: 0.1, paused: !watch.isRunning)) { _ in
            let laps = watch.current?.laps ?? []
            VStack(spacing: 0) {
                Text(Stopwatch.text(watch.elapsed())).font(.custom("Helvetica Neue", fixedSize: 34).weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6).padding(.top, 14)
                model.label(watch.isRunning ? (laps.isEmpty ? "Press the centre button for a lap" : "Lap \(laps.count + 1)   \(Stopwatch.text(watch.lap()))")
                    : watch.current == nil ? "Press Play to start" : "Stopped. Press Play to go on", 11)
                    .foregroundStyle(ScreenColor.quietText).monospacedDigit().padding(.top, 2)
                VStack(spacing: 0) {
                    ForEach(Array(laps.enumerated().suffix(model.layout.isTall ? 7 : 3).reversed()), id: \.offset) { i, lap in
                        HStack { model.label("Lap \(i + 1)"); Spacer(); model.label(Stopwatch.text(lap)) }
                            .padding(.horizontal, 8).frame(height: model.layout.rowHeight(on: model.path.screen))
                            .overlay(alignment: .top) { ScreenColor.rowLine.frame(height: 0.5) }
                    }
                }
                .padding(.top, 14)
            }
            .frame(maxWidth: .infinity)
        }
    }
}

extension PlayerModel {
    /// The first time there is no list to show, so Stopwatch opens the timer itself.
    func openStopwatch() {
        let watch = extras.stopwatch
        open(.extra(watch.current == nil && watch.sessions.isEmpty ? .timer : .stopwatch))
    }

    func timerTakes(_ button: WheelButton) -> Bool {
        switch button {
        case .playPause: extras.stopwatch.startOrStop()
        case .select: _ = extras.stopwatch.recordLap()
        default: return false
        }
        return true
    }

    func stopwatchRows(for extra: Extra) -> [Row] {
        let watch = extras.stopwatch
        func when(_ session: Stopwatch.Session) -> String { "\(session.started.formatted(Date.FormatStyle(locale: Clocks.locale).month(.abbreviated).day())), \(extras.clocks.time(session.started))" }
        switch extra {
        case .stopwatch:
            let timer = watch.current.map { session in
                [Row(title: watch.isRunning ? "Timer" : "Resume", detail: watch.isRunning ? "Running" : Stopwatch.text(session.total), opens: true) { [self] in
                    if !watch.isRunning { watch.startOrStop() }
                    open(.extra(.timer))
                }]
            } ?? []
            return timer + [Row(title: "New Timer", opens: true) { [self] in watch.startOver(); open(.extra(.timer)) }]
                + (watch.isRunning ? [] : watch.current.map { [link("Current Log", to: .log($0.id))] } ?? [])
                + watch.sessions.map { link(when($0), to: .log($0.id), detail: Stopwatch.text($0.total)) }
        case .log(let id):
            guard let session = watch[id] else { return [] }
            let laps = session.allLaps
            func line(_ title: String, _ detail: String) -> Row { link(title, to: .logMenu(id), detail: detail).plain }
            return [line("Date", Clocks.day(session.started)), line("Started", extras.clocks.time(session.started)), line("Total", Stopwatch.text(session.total))]
                + (laps.isEmpty ? [] : [line("Shortest Lap", Stopwatch.text(laps.min()!)), line("Longest Lap", Stopwatch.text(laps.max()!)), line("Average Lap", Stopwatch.text(session.total / Double(laps.count)))])
                + laps.enumerated().reversed().map { line("Lap \($0 + 1)", Stopwatch.text($1)) }
        case .logMenu(let id):
            func delete(_ title: String, _ work: @escaping () -> Void) -> Row { Row(title: title) { [self] in back(to: .extra(.stopwatch)); work(); move(to: path.selected) } }
            return [delete("Delete Log") { watch.delete(id) }, delete("Clear Logs") { watch.deleteAll() }]
        default: return []
        }
    }
}

extension Row {
    /// The same row without the arrow.
    var plain: Row { var row = self; row.opens = false; return row }
}
