import AppKit
import Observation

/// Controls another player on this Mac through its own scripting commands. Needs no login.
/// Music and Spotify share their codes, apart from the first half of each command and the cover.
@Observable class ScriptedApp: PlaybackSource {
    nonisolated struct Status: Sendable {
        var isPlaying: Bool, title: String, artist: String, album: String, duration: Double, position: Double, volume: Int, cover: String
    }

    @ObservationIgnored let bundleID: String
    @ObservationIgnored let events: AppEvents
    private(set) var nowPlaying: NowPlaying?
    private(set) var volume: Int?
    /// Why the app can't be controlled, until it answers again.
    private(set) var trouble: AppEvents.Failure?
    var isDenied: Bool { trouble == .denied }
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let suite: String
    @ObservationIgnored private let cover: String
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var volumeSending = false
    @ObservationIgnored private var volumeWanted: Int?

    /// `cover` is the property of a song that leads to its cover.
    init(bundleID: String, suite: String, cover: String) {
        self.bundleID = bundleID
        self.suite = suite
        self.cover = cover
        events = AppEvents(bundleID: bundleID)
    }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Each app has its own time units and covers.
    func read(_ status: Status) -> NowPlaying {
        NowPlaying(title: status.title, artist: status.artist, album: status.album, duration: status.duration,
                   elapsed: status.position, asOf: .now, isPlaying: status.isPlaying, appID: bundleID)
    }

    /// Poll only while this app is the source on screen.
    func setActive(_ active: Bool) {
        if active, polling == nil {
            polling = Task { [weak self] in
                while !Task.isCancelled { await self?.refresh(); try? await Task.sleep(for: .seconds(1)) }
            }
        } else if !active {
            polling?.cancel()
            polling = nil
        }
    }

    private func refresh() async {
        let cover = cover
        do {
            let status = try await ask { app -> Status? in
                let state = try app.get(AppEvents.property("pPlS")).enumCodeValue
                guard state != AppEvents.code("kPSS") else { return nil }
                let song = AppEvents.property("pTrk")
                func text(_ name: String) throws -> String { try app.text(AppEvents.property(name, of: song)) }
                return Status(isPlaying: state == AppEvents.code("kPSP"), title: try text("pnam"), artist: try text("pArt"), album: try text("pAlb"),
                              duration: try app.get(AppEvents.property("pDur", of: song)).doubleValue, position: try app.get(AppEvents.property("pPos")).doubleValue,
                              volume: Int(try app.get(AppEvents.property("pVol")).int32Value), cover: try text(cover))
            }
            guard let status else { return publish(nil) }
            if volumeWanted == nil && !volumeSending && volume != status.volume { volume = status.volume }
            publish(read(status))
        } catch { publish(nil) }
    }

    private func publish(_ new: NowPlaying?) {
        if let new, let nowPlaying { guard !nowPlaying.matches(new, at: .now) else { return } }
        else if new == nil && nowPlaying == nil { return }
        let old = nowPlaying
        nowPlaying = new
        if new == nil, let old { stopped(after: old) }
        onChange()
    }

    /// Called when the app stops playing.
    func stopped(after song: NowPlaying) {}

    /// Everything goes through here. A closed app is never asked, because asking could open it.
    @discardableResult func ask<T: Sendable>(_ work: @escaping @Sendable (AppEvents) throws -> T) async throws -> T {
        guard isRunning else { throw AppEvents.Failure.failed }
        do {
            let answer = try await events.run(work)
            if trouble != nil { trouble = nil }
            return answer
        } catch { note(error); throw error }
    }

    func note(_ error: any Error) {
        guard let failure = error as? AppEvents.Failure, failure != .failed, failure != trouble else { return }
        trouble = failure
    }

    private func tell(_ work: @escaping @Sendable (AppEvents) throws -> Void) {
        Task { try? await ask(work); await refresh() }
    }
    private func tell(_ command: String) { tell { [suite] app in try app.send(suite + command) } }

    func playPause() { tell("PlPs") }
    func pause() { tell("Paus") }
    func next() { tell("Next") }
    func previous() { tell("Prev") }
    func seek(to seconds: Double) {
        tell { try $0.set(AppEvents.property("pPos"), to: .init(double: max(0, min(seconds, 359_999)))) }
    }

    func setVolume(_ value: Int) {
        volume = max(0, min(100, value))
        volumeWanted = volume
        guard !volumeSending else { return }
        volumeSending = true
        Task {
            // The wheel turns faster than the app answers, so only send the latest value.
            while let v = volumeWanted {
                volumeWanted = nil
                try? await ask { try $0.set(AppEvents.property("pVol"), to: .init(int32: Int32(v))) }
            }
            volumeSending = false
        }
    }

    /// Opens the app in the background if needed. Returns false if it isn't installed.
    func launch() async -> Bool {
        if isRunning { return true }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return false }
        let quiet = NSWorkspace.OpenConfiguration()
        quiet.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: quiet)
        try? await Task.sleep(for: .seconds(3))
        return true
    }

    /// Opens the app if needed and starts something.
    func start(_ work: @escaping @Sendable (AppEvents) throws -> Void) async -> Bool {
        guard await launch(), (try? await ask(work)) != nil else { return false }
        // The app says it has stopped for a moment, until the song really starts.
        for _ in 0..<8 {
            await refresh()
            if nowPlaying?.isPlaying == true { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return true
    }
}
