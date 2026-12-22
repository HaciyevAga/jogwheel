import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security

/// The only way this app reaches the network. Everything except Spotify is refused.
nonisolated final class SpotifyHTTP: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = SpotifyHTTP()
    private let session = URLSession(configuration: .ephemeral)

    static func isAllowed(_ url: URL) -> Bool {
        guard url.scheme == "https", url.port == nil, url.user == nil, let host = url.host()?.lowercased() else { return false }
        return ["api.spotify.com", "accounts.spotify.com"].contains(host) || host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com")
    }

    func fetch(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, Self.isAllowed(url) else { throw URLError(.unsupportedURL) }
        let (data, response) = try await session.data(for: request, delegate: self)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }

    // A redirect could carry the login token somewhere else, so follow none.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

nonisolated struct PKCE: Sendable {
    let verifier: String
    var challenge: String { Self.base64url(Data(SHA256.hash(data: Data(verifier.utf8)))) }

    init(verifier: String = PKCE.random()) { self.verifier = verifier }

    static func random() -> String {
        var rng = SystemRandomNumberGenerator()  // cryptographically secure on Apple platforms
        return base64url(Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &rng) }))
    }
    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }
}

/// Keeps the Spotify refresh token in the login keychain.
nonisolated enum TokenStore {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "Jogwheel Spotify login", kSecAttrAccount: "refresh-token"]
    }
    static func load() -> String? {
        var result: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result) == errSecSuccess else { return nil }
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }
    static func save(_ token: String) -> Bool {
        let data = [kSecValueData: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, data as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        return SecItemAdd(query.merging(data) { $1 } as CFDictionary, nil) == errSecSuccess
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}

/// Reads the user's playlists and liked songs. Playback goes through SpotifyApp.
@Observable final class SpotifyLibrary: NSObject, ASWebAuthenticationPresentationContextProviding {
    enum State { case disconnected, connecting, connected, expired }
    enum Problem: LocalizedError {
        case badClientID, cancelled, refused(String), expired, forbidden, busy, offline, keychain
        var errorDescription: String? {
            switch self {
            case .badClientID: "A Client ID is 32 letters and numbers. Copy it again from the Spotify dashboard."
            case .cancelled: "Login was cancelled."
            case .refused(let why): "Spotify refused the login (\(why)). Check the Client ID and redirect URI."
            case .expired: "Your Spotify login ended. Connect again."
            case .forbidden: "Spotify won't share this list."
            case .busy: "Spotify is busy. Try again in a minute."
            case .offline: "Can't reach Spotify. Check your connection."
            case .keychain: "Couldn't save the login in your keychain."
            }
        }
    }
    struct Playlist: Hashable { var id: String; var name: String; var uri: String }
    struct Song: Hashable { var name: String; var artist: String; var uri: String }
    enum List: Hashable { case liked, playlist(String) }
    /// How loading is going. Counts visits, so that a slow reply can't disturb what was opened after it.
    struct Load { var isLoading = false; var problem: String?; fileprivate var visit = 0 }

    nonisolated static let scheme = "io.github.haciyevaga.jogwheel"
    nonisolated static let redirect = "\(scheme)://callback"

    private(set) var state: State
    private(set) var playlists: [Playlist] = []
    private(set) var songs: [Song] = []
    private(set) var playlistsLoad = Load()
    private(set) var songsLoad = Load()

    @ObservationIgnored private var morePlaylists: URL?
    @ObservationIgnored private var moreSongs: URL?
    @ObservationIgnored private var access: (token: String, until: Date)?
    @ObservationIgnored private let fetch: Fetch
    @ObservationIgnored private var refreshing: Task<String, Error>?
    @ObservationIgnored private var session: ASWebAuthenticationSession?

    var clientID: String { UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" }

    typealias Fetch = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    /// Tests answer for Spotify, and bring a login so that they never touch the keychain.
    init(access: (token: String, until: Date)? = nil, fetch: @escaping Fetch = { try await SpotifyHTTP.shared.fetch($0) }) {
        self.access = access
        self.fetch = fetch
        // The flag avoids a keychain prompt for people who never connected Spotify.
        state = access != nil || UserDefaults.standard.bool(forKey: "spotifyConnected") ? .connected : .disconnected
    }

    nonisolated static func isValid(clientID: String) -> Bool { clientID.wholeMatch(of: /[0-9a-fA-F]{32}/) != nil }

    // MARK: Login

    func connect(clientID: String) async throws {
        guard Self.isValid(clientID: clientID) else { throw Problem.badClientID }
        let before = state
        state = .connecting
        do {
            let pkce = PKCE(), check = PKCE.random()
            var page = URLComponents(string: "https://accounts.spotify.com/authorize")!
            page.queryItems = [
                .init(name: "client_id", value: clientID), .init(name: "response_type", value: "code"),
                .init(name: "redirect_uri", value: Self.redirect), .init(name: "state", value: check),
                .init(name: "scope", value: "playlist-read-private user-library-read"),
                .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: pkce.challenge),
            ]
            let code = try Self.code(from: try await authorize(page.url!), expecting: check)
            let reply = try await token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                                         "client_id": clientID, "code_verifier": pkce.verifier])
            guard let refresh = reply.refresh_token, TokenStore.save(refresh) else { throw Problem.keychain }
            UserDefaults.standard.set(clientID, forKey: "spotifyClientID")
            UserDefaults.standard.set(true, forKey: "spotifyConnected")
            state = .connected
            playlists = []
            await loadPlaylists()
        } catch {
            state = before
            throw error
        }
    }

    nonisolated static func code(from callback: URL, expecting check: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == check else { throw Problem.refused("the reply didn't match") }
        guard let code = value("code") else { throw Problem.refused(String((value("error") ?? "no code").prefix(60))) }
        return code
    }

    private func authorize(_ url: URL) async throws -> URL {
        defer { session = nil }
        return try await withCheckedThrowingContinuation { done in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(Self.scheme)) { @Sendable callback, _ in
                if let callback { done.resume(returning: callback) } else { done.resume(throwing: Problem.cancelled) }
            }
            session.presentationContextProvider = self
            self.session = session
            session.start()
        }
    }
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { NSApp.keyWindow ?? ASPresentationAnchor() }

    func disconnect() { forget(.disconnected) }

    private func forget(_ new: State) {
        TokenStore.delete()
        UserDefaults.standard.removeObject(forKey: "spotifyConnected")
        access = nil
        playlists = []; songs = []; morePlaylists = nil; moreSongs = nil
        playlistsLoad = Load(visit: playlistsLoad.visit + 1); songsLoad = Load(visit: songsLoad.visit + 1)
        state = new
    }

    private struct TokenReply: Decodable { var access_token: String; var expires_in: Double; var refresh_token: String? }

    private func token(_ fields: [String: String]) async throws -> TokenReply {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet.alphanumerics.intersection(.init(charactersIn: "\0"..."\u{7F}")).union(.init(charactersIn: "-._~"))
        request.httpBody = Data(fields.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: safe)!)" }.joined(separator: "&").utf8)
        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await fetch(request) } catch { throw Problem.offline }
        if response.statusCode == 400 || response.statusCode == 401 {
            struct Reason: Decodable { var error: String? }
            let why = (try? JSONDecoder().decode(Reason.self, from: data))?.error ?? "error \(response.statusCode)"
            throw why == "invalid_grant" ? Problem.expired : .refused(why)
        }
        guard response.statusCode == 200, let reply = try? JSONDecoder().decode(TokenReply.self, from: data) else { throw Problem.busy }
        access = (reply.access_token, .now.addingTimeInterval(reply.expires_in - 60))
        return reply
    }

    private func accessToken() async throws -> String {
        if let access, access.until > .now { return access.token }
        // Spotify may replace the refresh token each time, so two refreshes must never overlap.
        if let refreshing { return try await refreshing.value }
        let task = Task { () throws -> String in
            guard let refresh = TokenStore.load() else { throw Problem.expired }
            let reply = try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID])
            if let new = reply.refresh_token, !TokenStore.save(new) { throw Problem.keychain }
            return reply.access_token
        }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    // MARK: Lists

    nonisolated struct Page<Item: Decodable>: Decodable { var items: [Item?]?; var next: URL? }
    nonisolated struct PlaylistItem: Decodable { var id: String?; var name: String?; var uri: String? }
    nonisolated struct SongItem: Decodable {
        struct Artist: Decodable { var name: String? }
        struct Details: Decodable { var name: String?; var uri: String?; var artists: [Artist]? }
        var details: Details?
        private enum Key: CodingKey { case item, track }
        init(from decoder: Decoder) throws {
            // Playlists use "item" since February 2026; liked songs still use "track".
            let box = try decoder.container(keyedBy: Key.self)
            details = (try? box.decode(Details.self, forKey: .item)) ?? (try? box.decode(Details.self, forKey: .track))
        }
    }

    private func get<T: Decodable>(_ url: URL, as type: T.Type) async throws -> T {
        for attempt in 0...1 {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
            let data: Data, response: HTTPURLResponse
            do { (data, response) = try await fetch(request) } catch { throw Problem.offline }
            switch response.statusCode {
            case 200:
                guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw Problem.forbidden }
                return value
            case 401 where attempt == 0: access = nil
            case 401: throw Problem.expired
            case 403, 404: throw Problem.forbidden
            default: throw Problem.busy
            }
        }
        throw Problem.expired
    }

    /// Fetches a page. Gives nil if that failed, or if something else has been opened since.
    private func page<Item: Decodable>(_ url: URL, of type: Item.Type, _ load: ReferenceWritableKeyPath<SpotifyLibrary, Load>) async -> Page<Item>? {
        let visit = self[keyPath: load].visit + 1
        self[keyPath: load] = Load(isLoading: true, visit: visit)
        do {
            let page = try await get(url, as: Page<Item>.self)
            guard self[keyPath: load].visit == visit else { return nil }
            self[keyPath: load].isLoading = false
            return page
        } catch Problem.expired { forget(.expired) } catch {
            if self[keyPath: load].visit == visit { self[keyPath: load] = Load(problem: error.localizedDescription, visit: visit) }
        }
        return nil
    }

    func loadPlaylists() async {
        guard state == .connected, playlists.isEmpty, !playlistsLoad.isLoading else { return }
        await fetchPlaylists(URL(string: "https://api.spotify.com/v1/me/playlists?limit=50")!)
    }

    private func fetchPlaylists(_ url: URL) async {
        guard let page = await page(url, of: PlaylistItem.self, \.playlistsLoad) else { return }
        playlists += (page.items ?? []).compactMap { p in
            guard let p, let id = p.id, let uri = p.uri, SpotifyApp.isSafe(uri: uri) else { return nil }
            return Playlist(id: id, name: p.name ?? "Untitled playlist", uri: uri)
        }
        morePlaylists = page.next
    }

    func open(_ list: List) async {
        songs = []
        moreSongs = nil
        switch list {
        case .liked: await fetchSongs(URL(string: "https://api.spotify.com/v1/me/tracks?limit=50")!)
        case .playlist(let id): await fetchSongs(URL(string: "https://api.spotify.com/v1/playlists")!.appending(path: id).appending(path: "items").appending(queryItems: [.init(name: "limit", value: "50")]))
        }
    }

    private func fetchSongs(_ url: URL) async {
        guard let page = await page(url, of: SongItem.self, \.songsLoad) else { return }
        songs += (page.items ?? []).compactMap { s in
            guard let d = s?.details, let uri = d.uri, SpotifyApp.isSafe(uri: uri) else { return nil }
            return Song(name: d.name ?? "Untitled", artist: (d.artists ?? []).compactMap(\.name).joined(separator: ", "), uri: uri)
        }
        moreSongs = page.next
    }

    /// Call as the user nears the end of a list.
    func loadMorePlaylists() async {
        guard !playlistsLoad.isLoading, let url = morePlaylists else { return }
        morePlaylists = nil
        await fetchPlaylists(url)
    }
    func loadMoreSongs() async {
        guard !songsLoad.isLoading, let url = moreSongs else { return }
        moreSongs = nil
        await fetchSongs(url)
    }
}
