import AppKit
import Observation

/// Controls another player on this Mac through its own scripting commands. Needs no login.
@Observable class ScriptedApp: PlaybackSource {
    @ObservationIgnored let bundleID: String
    private(set) var nowPlaying: NowPlaying?
    private(set) var volume: Int?
    private(set) var isDenied = false
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private let statusScript: String
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var volumeSending = false
    @ObservationIgnored private var volumeWanted: Int?

    /// `cover` is the script for the last status field; `t` is the current song.
    init(bundleID: String, cover: String) {
        self.bundleID = bundleID
        statusScript = """
            with timeout of 3 seconds
            tell application id "\(bundleID)"
            if player state is stopped then return {0}
            set s to 1
            if player state is playing then set s to 2
            set t to current track
            return {s, name of t, artist of t, album of t, duration of t, player position, sound volume, \(cover)}
            end tell
            end timeout
            """
    }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Turns the status fields into a song. Each app has its own time units and covers.
    func read(_ fields: [AppScript.Field]) -> NowPlaying {
        NowPlaying(title: fields[1].text, artist: fields[2].text, album: fields[3].text, duration: fields[4].number,
                   elapsed: fields[5].number, asOf: .now, isPlaying: fields[0].number == 2, appID: bundleID)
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
        // Asking a closed app a question would launch it.
        guard isRunning else { return publish(nil) }
        do {
            let f = try await AppScript.shared.run(statusScript, reuse: true)
            if isDenied { isDenied = false }
            guard f.count >= 8, f[0].number > 0 else { return publish(nil) }
            if volumeWanted == nil && !volumeSending && volume != Int(f[6].number) { volume = Int(f[6].number) }
            publish(read(f))
        } catch { note(error); publish(nil) }
    }

    private func note(_ error: any Error) {
        if case AppScript.Failure.denied = error, !isDenied { isDenied = true }
    }

    private func publish(_ new: NowPlaying?) {
        if let new, let nowPlaying { guard !nowPlaying.matches(new, at: .now) else { return } }
        else if new == nil && nowPlaying == nil { return }
        nowPlaying = new
        onChange()
    }

    private func wrap(_ command: String, seconds: Int) -> String {
        "with timeout of \(seconds) seconds\ntell application id \"\(bundleID)\"\n\(command)\nend tell\nend timeout"
    }

    /// Asks the app something, unless it is closed.
    func ask(_ command: String) async throws -> [AppScript.Field] {
        guard isRunning else { throw AppScript.Failure.failed }
        do {
            let answer = try await AppScript.shared.run(wrap(command, seconds: 20))
            if isDenied { isDenied = false }
            return answer
        } catch { note(error); throw error }
    }

    func askData(_ command: String) async throws -> Data {
        guard isRunning else { throw AppScript.Failure.failed }
        return try await AppScript.shared.data(wrap(command, seconds: 5))
    }

    private func tell(_ command: String) {
        guard isRunning else { return }
        Task {
            _ = try? await AppScript.shared.run(wrap(command, seconds: 3))
            await refresh()
        }
    }

    func playPause() { tell("playpause") }
    func pause() { tell("pause") }
    func next() { tell("next track") }
    func previous() { tell("previous track") }
    func seek(to seconds: Double) { tell("set player position to \(Int(max(0, min(seconds, 359_999))))") }

    func setVolume(_ value: Int) {
        volume = max(0, min(100, value))
        volumeWanted = volume
        guard !volumeSending else { return }
        volumeSending = true
        Task {
            // The wheel turns faster than the app answers, so only send the latest value.
            while let v = volumeWanted {
                volumeWanted = nil
                _ = try? await AppScript.shared.run(wrap("set sound volume to \(v)", seconds: 3))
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

    /// Opens the app if needed and starts something. The caller makes sure the command is safe.
    func start(_ command: String) async -> Bool {
        guard await launch() else { return false }
        do {
            _ = try await AppScript.shared.run(wrap(command, seconds: 5))
            await refresh()
            return true
        } catch { note(error); return false }
    }
}

/// Runs AppleScript off the main thread, one at a time: the first call can wait on a permission prompt.
nonisolated final class AppScript: @unchecked Sendable {
    static let shared = AppScript()
    struct Field: Sendable { var text: String; var number: Double }
    enum Failure: Error { case denied, failed }

    private let queue = DispatchQueue(label: "jogwheel.app-script")
    private var compiled: [String: NSAppleScript] = [:]  // touched only on `queue`

    func run(_ source: String, reuse: Bool = false) async throws -> [Field] {
        try await onQueue {
            let result = try self.execute(source, reuse: reuse)
            guard result.numberOfItems > 0 else { return [] }
            return (1...result.numberOfItems).map {
                let item = result.atIndex($0)
                return Field(text: String((item?.stringValue ?? "").prefix(300)), number: item?.doubleValue ?? 0)
            }
        }
    }

    func data(_ source: String) async throws -> Data { try await onQueue { try self.execute(source, reuse: false).data } }

    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in queue.async { done.resume(with: Result { try work() }) } }
    }

    private func execute(_ source: String, reuse: Bool) throws -> NSAppleEventDescriptor {
        guard let script = compiled[source] ?? NSAppleScript(source: source) else { throw Failure.failed }
        if reuse { compiled[source] = script }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            throw (error[NSAppleScript.errorNumber] as? Int) == -1743 ? Failure.denied : Failure.failed
        }
        return result
    }
}
