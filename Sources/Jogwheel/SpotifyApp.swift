import Foundation

/// The Spotify app on this Mac.
final class SpotifyApp: ScriptedApp {
    nonisolated static let bundleID = "com.spotify.client"

    init() { super.init(bundleID: Self.bundleID, suite: "spfy", cover: "aUrl") }

    override func read(_ status: Status) -> NowPlaying {
        var song = super.read(status)
        song.duration /= 1000
        song.artwork = URL(string: status.cover).flatMap { SpotifyHTTP.isAllowed($0) ? .spotify($0) : nil }
        return song
    }

    /// Only plain Spotify IDs are played, whatever the network sends.
    nonisolated static func isSafe(uri: String) -> Bool {
        uri.wholeMatch(of: /spotify:(track|episode|playlist):[A-Za-z0-9]{22}/) != nil
    }

    /// Opens Spotify if needed. Returns false if the item can't be played this way.
    func play(uri: String, in context: String? = nil) async -> Bool {
        guard Self.isSafe(uri: uri), context.map(Self.isSafe) ?? true else { return false }
        return await start { app in
            var what = ["----": AppEvents.Item(string: uri)]
            if let context { what["cotx"] = .init(string: context) }
            try app.send("spfyPCtx", what, seconds: 5)
        }
    }
}
