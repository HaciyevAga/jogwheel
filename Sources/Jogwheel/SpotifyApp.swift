import AppKit
import Observation

/// Controls the Spotify app on this Mac through its own scripting commands. Needs no login.
@Observable final class SpotifyApp: PlaybackSource {
    nonisolated static let bundleID = "com.spotify.client"

    private(set) var nowPlaying: NowPlaying?
    private(set) var volume: Int?
    private(set) var isDenied = false
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var volumeSending = false
    @ObservationIgnored private var volumeWanted: Int?

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty }

    /// Poll only while Spotify is the source on screen.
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
            let f = try await SpotifyScript.shared.run(Self.statusScript, reuse: true)
            if isDenied { isDenied = false }
            guard f.count >= 8, f[0].number > 0 else { return publish(nil) }
            if volumeWanted == nil && !volumeSending && volume != Int(f[6].number) { volume = Int(f[6].number) }
            publish(NowPlaying(title: f[1].text, artist: f[2].text, album: f[3].text, duration: f[4].number / 1000,
                               elapsed: f[5].number, asOf: .now, isPlaying: f[0].number == 2, appID: Self.bundleID,
                               artwork: URL(string: f[7].text).flatMap { SpotifyHTTP.isAllowed($0) ? .spotify($0) : nil }))
        } catch SpotifyScript.Failure.denied {
            if !isDenied { isDenied = true }
            publish(nil)
        } catch { publish(nil) }
    }

    private func publish(_ new: NowPlaying?) {
        if let new, let nowPlaying { guard !nowPlaying.matches(new, at: .now) else { return } }
        else if new == nil && nowPlaying == nil { return }
        nowPlaying = new
        onChange()
    }

    private static let statusScript = """
        with timeout of 3 seconds
        tell application id "\(bundleID)"
        if player state is stopped then return {0}
        set s to 1
        if player state is playing then set s to 2
        set t to current track
        return {s, name of t, artist of t, album of t, duration of t, player position, sound volume, artwork url of t}
        end tell
        end timeout
        """

    private func tell(_ command: String) {
        guard isRunning else { return }
        Task {
            _ = try? await SpotifyScript.shared.run("with timeout of 3 seconds\ntell application id \"\(Self.bundleID)\" to \(command)\nend timeout")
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
            // The wheel turns faster than Spotify answers, so only send the latest value.
            while let v = volumeWanted {
                volumeWanted = nil
                _ = try? await SpotifyScript.shared.run("with timeout of 3 seconds\ntell application id \"\(Self.bundleID)\" to set sound volume to \(v)\nend timeout")
            }
            volumeSending = false
        }
    }

    /// Only plain Spotify IDs reach the script, so nothing from the network can add commands to it.
    nonisolated static func isSafe(uri: String) -> Bool {
        uri.wholeMatch(of: /spotify:(track|episode|playlist):[A-Za-z0-9]{22}/) != nil
    }

    /// Opens Spotify if needed. Returns false if the item can't be played this way.
    func play(uri: String, in context: String? = nil) async -> Bool {
        guard Self.isSafe(uri: uri), context.map(Self.isSafe) ?? true else { return false }
        if !isRunning {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else { return false }
            let quiet = NSWorkspace.OpenConfiguration()
            quiet.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: app, configuration: quiet)
            try? await Task.sleep(for: .seconds(3))
        }
        let place = context.map { " in context \"\($0)\"" } ?? ""
        do {
            _ = try await SpotifyScript.shared.run("with timeout of 5 seconds\ntell application id \"\(Self.bundleID)\" to play track \"\(uri)\"\(place)\nend timeout")
            await refresh()
            return true
        } catch SpotifyScript.Failure.denied { isDenied = true; return false } catch { return false }
    }
}

/// Runs AppleScript off the main thread, one at a time: the first call can wait on a permission prompt.
nonisolated final class SpotifyScript: @unchecked Sendable {
    static let shared = SpotifyScript()
    struct Field: Sendable { var text: String; var number: Double }
    enum Failure: Error { case denied, failed }

    private let queue = DispatchQueue(label: "jogwheel.spotify-script")
    private var compiled: [String: NSAppleScript] = [:]  // touched only on `queue`

    func run(_ source: String, reuse: Bool = false) async throws -> [Field] {
        try await withCheckedThrowingContinuation { done in
            queue.async { done.resume(with: Result { try self.execute(source, reuse: reuse) }) }
        }
    }

    private func execute(_ source: String, reuse: Bool) throws -> [Field] {
        guard let script = compiled[source] ?? NSAppleScript(source: source) else { throw Failure.failed }
        if reuse { compiled[source] = script }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            throw (error[NSAppleScript.errorNumber] as? Int) == -1743 ? Failure.denied : Failure.failed
        }
        guard result.numberOfItems > 0 else { return [] }
        return (1...result.numberOfItems).map {
            let item = result.atIndex($0)
            return Field(text: String((item?.stringValue ?? "").prefix(300)), number: item?.doubleValue ?? 0)
        }
    }
}
