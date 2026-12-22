import Foundation

/// The Spotify app on this Mac.
final class SpotifyApp: ScriptedApp {
    nonisolated static let bundleID = "com.spotify.client"

    init() { super.init(bundleID: Self.bundleID, cover: "artwork url of t") }

    override func read(_ fields: [AppScript.Field]) -> NowPlaying {
        var song = super.read(fields)
        song.duration /= 1000
        song.artwork = URL(string: fields[7].text).flatMap { SpotifyHTTP.isAllowed($0) ? .spotify($0) : nil }
        return song
    }

    /// Only plain Spotify IDs reach the script, so nothing from the network can add commands to it.
    nonisolated static func isSafe(uri: String) -> Bool {
        uri.wholeMatch(of: /spotify:(track|episode|playlist):[A-Za-z0-9]{22}/) != nil
    }

    /// Opens Spotify if needed. Returns false if the item can't be played this way.
    func play(uri: String, in context: String? = nil) async -> Bool {
        guard Self.isSafe(uri: uri), context.map(Self.isSafe) ?? true else { return false }
        return await start("play track \"\(uri)\"" + (context.map { " in context \"\($0)\"" } ?? ""))
    }
}
