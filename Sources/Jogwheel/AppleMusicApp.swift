import Foundation
import Observation

/// Apple's Music app on this Mac, and the playlists in it.
@Observable final class AppleMusicApp: ScriptedApp {
    nonisolated static let bundleID = "com.apple.Music"
    struct Playlist: Hashable { var id: String; var name: String }
    nonisolated struct Song: Hashable, Sendable { var id: String; var name: String; var artist: String }

    private(set) var playlists: [Playlist] = []
    private(set) var songs: [Song] = []
    private(set) var isLoading = false
    private(set) var problem: String?

    private static let part = 200
    @ObservationIgnored private var openPlaylist: String?
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var total = 0
    /// Counts loads, so that a slow reply can't fill a list opened after it.
    @ObservationIgnored private var visit = 0

    init(bundleID: String = AppleMusicApp.bundleID) { super.init(bundleID: bundleID, cover: "persistent ID of t") }

    override func read(_ fields: [AppScript.Field]) -> NowPlaying {
        var song = super.read(fields)
        song.artwork = Self.isSafe(id: fields[7].text) ? .appleMusic(fields[7].text) : nil
        return song
    }

    /// Only plain IDs reach a script, never names, which anyone can choose.
    nonisolated static func isSafe(id: String) -> Bool { id.wholeMatch(of: /[0-9A-F]{16}/) != nil }

    /// The cover of the current song, unless Music has moved on to another.
    func artwork(of id: String) async -> Data? {
        guard Self.isSafe(id: id) else { return nil }
        return try? await askData("if persistent ID of current track is not \"\(id)\" then error \"changed\"\nreturn raw data of artwork 1 of current track")
    }

    // MARK: Lists

    /// Runs `script` unless Music is closed. Gives nil if it failed or the user has opened something else since.
    private func load(_ script: String) async -> [AppScript.Field]? {
        visit += 1
        problem = nil
        isLoading = isRunning
        guard isRunning else { return nil }
        let mine = visit, reply = try? await ask(script)
        guard mine == visit else { return nil }
        isLoading = false
        if reply == nil { problem = "Music didn't answer. Try again." }
        return reply
    }

    func loadPlaylists() async {
        guard let reply = await load("""
            set found to (every playlist whose special kind is none and class is not library playlist)
            set out to {}
            repeat with p in found
            set out to out & {persistent ID of p, name of p}
            end repeat
            return out
            """) else { return }
        playlists = stride(from: 0, to: reply.count - 1, by: 2).compactMap {
            Self.isSafe(id: reply[$0].text) ? Playlist(id: reply[$0].text, name: reply[$0 + 1].text) : nil
        }
    }

    func open(_ playlist: String) async {
        openPlaylist = playlist
        songs = []
        asked = 0
        total = 0
        await fetchSongs()
    }

    /// Call as the user nears the end of a list.
    func loadMoreSongs() async {
        guard !isLoading, asked < total else { return }
        await fetchSongs()
    }

    private func fetchSongs() async {
        guard let openPlaylist, Self.isSafe(id: openPlaylist) else { return }
        guard let reply = await load("""
            set p to first playlist whose persistent ID is "\(openPlaylist)"
            set n to count of tracks of p
            set z to \(asked + Self.part)
            if z > n then set z to n
            if z < \(asked + 1) then return {n}
            return {n} & (name of tracks \(asked + 1) thru z of p) & (artist of tracks \(asked + 1) thru z of p) & (persistent ID of tracks \(asked + 1) thru z of p)
            """) else { return }
        guard let page = Self.songs(from: reply) else { problem = "Music didn't answer. Try again."; return }
        asked += Self.part
        total = page.total
        songs += page.songs
    }

    /// The reply is one flat list: how many songs the playlist has, then this part's names, artists and IDs.
    nonisolated static func songs(from fields: [AppScript.Field]) -> (total: Int, songs: [Song])? {
        guard let first = fields.first, fields.count % 3 == 1 else { return nil }
        let count = fields.count / 3
        return (Int(first.number), (1..<(count + 1)).compactMap { i in
            let id = fields[i + 2 * count].text
            return isSafe(id: id) ? Song(id: id, name: fields[i].text, artist: fields[i + count].text) : nil
        })
    }

    /// Plays a song within its playlist, or the whole playlist. Opens Music if needed.
    func play(playlist: String, song: String? = nil) async -> Bool {
        guard Self.isSafe(id: playlist), song.map(Self.isSafe) ?? true else { return false }
        let list = "(first playlist whose persistent ID is \"\(playlist)\")"
        return await start(song.map { "play (first track of \(list) whose persistent ID is \"\($0)\")" } ?? "play \(list)")
    }
}
