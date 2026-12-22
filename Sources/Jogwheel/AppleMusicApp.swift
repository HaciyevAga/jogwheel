import Foundation
import Observation

/// Apple's Music app on this Mac, and the playlists in it. All its songs count as one more playlist.
@Observable final class AppleMusicApp: ScriptedApp {
    nonisolated static let bundleID = "com.apple.Music"
    nonisolated struct Playlist: Hashable, Sendable { var id: String; var name: String }
    nonisolated struct Song: Hashable, Sendable { var id: String; var name: String; var artist: String }

    private(set) var playlists: [Playlist] = []
    private(set) var songs: [Song] = []
    private(set) var isLoading = false
    private(set) var problem: String?

    @ObservationIgnored private var openPlaylist: String?
    @ObservationIgnored private var asked = 0
    @ObservationIgnored private var total = 0
    /// Counts loads, so that a slow reply can't fill a list opened after it.
    @ObservationIgnored private var visit = 0

    init(bundleID: String = AppleMusicApp.bundleID) { super.init(bundleID: bundleID, suite: "hook", cover: "pPIS") }

    override func read(_ status: Status) -> NowPlaying {
        var song = super.read(status)
        song.artwork = Self.isSafe(id: status.cover) ? .appleMusic(status.cover) : nil
        return song
    }

    nonisolated static func isSafe(id: String) -> Bool { id.wholeMatch(of: /[0-9A-F]{16}/) != nil }

    /// The cover of the current song, unless Music has moved on to another.
    func artwork(of id: String) async -> Data? {
        try? await ask { app in
            let song = AppEvents.property("pTrk")
            guard try app.text(AppEvents.property("pPIS", of: song)) == id else { throw AppEvents.Failure.failed }
            return try app.get(AppEvents.property("pRaw", of: AppEvents.item("cArt", 1, of: song)), seconds: 5).data
        }
    }

    // MARK: Lists

    /// Gives nil if Music is closed, it failed, or the user has opened something else since.
    private func load<T: Sendable>(_ work: @escaping @Sendable (AppEvents) throws -> T) async -> T? {
        visit += 1
        problem = nil
        isLoading = isRunning
        guard isRunning else { return nil }
        let mine = visit, reply = try? await ask(work)
        guard mine == visit else { return nil }
        isLoading = false
        if reply == nil { problem = "Music didn't answer. Try again." }
        return reply
    }

    func loadPlaylists() async {
        let found = await load { app in
            func all(_ name: String) -> AppEvents.Item { AppEvents.property(name, of: AppEvents.every("cPly")) }
            let kinds = AppEvents.list(try app.get(all("pSpK"), seconds: 10)).map(\.enumCodeValue)
            guard let lists = Self.playlists(ids: try app.texts(all("pPIS")), names: try app.texts(all("pnam")), kinds: kinds) else { throw AppEvents.Failure.failed }
            // Leave out "All Songs" while there are none.
            return try lists.filter { try $0.name != Self.allSongs || Self.count(in: $0.id, app) > 0 }
        }
        if let found { playlists = found }
    }

    private nonisolated static let allSongs = "All Songs"

    /// The user's own playlists, after the built-in list of everything. Other built-in lists and folders are left out.
    nonisolated static func playlists(ids: [String], names: [String], kinds: [OSType]) -> [Playlist]? {
        guard ids.count == names.count, ids.count == kinds.count else { return nil }
        let everything = ids.indices.filter { kinds[$0] == AppEvents.code("kSpZ") }.map { Playlist(id: ids[$0], name: allSongs) }
        let own = ids.indices.filter { kinds[$0] == AppEvents.code("kNon") }.map { Playlist(id: ids[$0], name: names[$0]) }
        return (everything + own).filter { isSafe(id: $0.id) }
    }

    private nonisolated static func list(_ id: String) -> AppEvents.Item { AppEvents.first("cPly", where: "pPIS", is: id) }
    private nonisolated static func count(in id: String, _ app: AppEvents) throws -> Int {
        Int(try app.send("corecnte", ["----": list(id), "kocl": .init(typeCode: AppEvents.code("cTrk"))], seconds: 10).int32Value)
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
        guard let id = openPlaylist else { return }
        let from = asked + 1, to = asked + 200
        guard let page = await load({ app -> (total: Int, songs: [Song]) in
            let total = try Self.count(in: id, app)
            guard total >= from else { return (total, []) }
            func all(_ name: String) throws -> [String] { try app.texts(AppEvents.property(name, of: AppEvents.items("cTrk", from...min(to, total), of: Self.list(id)))) }
            guard let songs = Self.songs(ids: try all("pPIS"), names: try all("pnam"), artists: try all("pArt")) else { throw AppEvents.Failure.failed }
            return (total, songs)
        }) else { return }
        asked = to
        total = page.total
        songs += page.songs
    }

    /// Nil if the lists don't line up, as when the playlist changes while it is read.
    nonisolated static func songs(ids: [String], names: [String], artists: [String]) -> [Song]? {
        guard ids.count == names.count, ids.count == artists.count else { return nil }
        return ids.indices.map { Song(id: ids[$0], name: names[$0], artist: artists[$0]) }.filter { isSafe(id: $0.id) }
    }

    // MARK: Playing

    /// The playlist a picked song came from. Music plays such a song alone, so Jogwheel moves on to the next one itself.
    nonisolated struct Run: Sendable {
        var playlist: String, songs: [String], index: Int

        /// Where a step leads, or nil at either end, or if Music has since moved to a song from elsewhere.
        func step(_ by: Int, from song: ArtworkRef?) -> Run? {
            guard songs.indices.contains(index), song == .appleMusic(songs[index]), songs.indices.contains(index + by) else { return nil }
            return Run(playlist: playlist, songs: songs, index: index + by)
        }
    }
    @ObservationIgnored private var run: Run?

    /// Plays a song and then the rest of its playlist, or the whole playlist. Opens Music if needed.
    func play(playlist: String, song: String? = nil) async -> Bool {
        run = nil
        guard let song else { return await start { try $0.send("hookPlay", ["----": Self.list(playlist)], seconds: 10) } }
        guard await play(song, in: playlist) else { return false }
        let songs = try? await ask { try $0.texts(AppEvents.property("pPIS", of: AppEvents.every("cTrk", of: Self.list(playlist)))) }
        if let songs, let index = songs.firstIndex(of: song) { run = Run(playlist: playlist, songs: songs, index: index) }
        return true
    }

    private func play(_ song: String, in playlist: String) async -> Bool {
        await start { try $0.send("hookPlay", ["----": AppEvents.first("cTrk", where: "pPIS", is: song, of: Self.list(playlist))], seconds: 10) }
    }

    private func move(_ by: Int, from song: ArtworkRef?) -> Bool {
        guard let next = run?.step(by, from: song) else { return false }
        run = next
        Task { _ = await play(next.songs[next.index], in: next.playlist) }
        return true
    }

    override func next() { if !move(1, from: nowPlaying?.artwork) { super.next() } }
    override func previous() { if !move(-1, from: nowPlaying?.artwork) { super.previous() } }

    // ponytail: only noticed while Apple Music is on screen, because only then is Music asked. "Play all" needs no help.
    override func stopped(after song: NowPlaying) {
        if song.isPlaying, song.position(at: .now) >= song.duration - 1.5 { _ = move(1, from: song.artwork) }
    }
}
