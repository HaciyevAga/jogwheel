import Foundation

nonisolated struct NowPlaying: Equatable, Sendable {
    var title: String
    var artist = ""
    var album = ""
    var duration = 0.0
    var elapsed = 0.0
    /// When `elapsed` was true.
    var asOf = Date.now
    var isPlaying = false
    var appID: String?
    var artwork: ArtworkRef?
    /// "3 of 12", when the source says where in its queue the song is.
    var sequence = ""
    /// Audiobooks can play faster or slower.
    var rate = 1.0

    func position(at date: Date) -> Double {
        let moved = isPlaying ? max(0, date.timeIntervalSince(asOf)) * rate : 0
        let now = max(0, elapsed + moved)
        return duration > 0 ? min(now, duration) : now
    }

    /// Same song and state, at the position we already expected. Nothing to redraw.
    func matches(_ other: NowPlaying, at date: Date) -> Bool {
        var aligned = other
        aligned.elapsed = elapsed
        aligned.asOf = asOf
        return self == aligned && abs(position(at: date) - other.position(at: date)) < 0.75
    }
}

nonisolated enum ArtworkRef: Hashable, Sendable {
    case file(String)
    case spotify(URL)
    /// The ID of a song in the Music app.
    case appleMusic(String)
}

protocol PlaybackSource: AnyObject {
    var nowPlaying: NowPlaying? { get }
    /// 0...100, or nil when this source has no volume of its own.
    var volume: Int? { get }
    func setVolume(_ value: Int)
    func playPause()
    func pause()
    func next()
    func previous()
    func seek(to seconds: Double)
}

nonisolated enum SourceChoice: String, CaseIterable, Sendable {
    case auto, appleMusic, spotify, files
    var title: String {
        switch self {
        case .auto: "Auto"
        case .appleMusic: "Apple Music"
        case .spotify: "Spotify"
        case .files: "My Files"
        }
    }
    /// The source this always shows, or nil for Auto.
    var kind: SourceKind? {
        switch self {
        case .auto: nil
        case .appleMusic: .appleMusic
        case .spotify: .spotify
        case .files: .files
        }
    }
}

nonisolated enum SourceKind: Sendable {
    case files, appleMusic, spotify, system

    /// The source that controls another app.
    init(app: String?) {
        self = switch app {
        case AppleMusicApp.bundleID: .appleMusic
        case SpotifyApp.bundleID: .spotify
        default: .system
        }
    }
}

/// Auto follows whatever is playing. When nothing is, it stays on what was playing last.
nonisolated func pickSource(choice: SourceChoice, current: SourceKind, filesLoaded: Bool, filesPlaying: Bool,
                            systemApp: String?, systemPlaying: Bool) -> SourceKind {
    if let kind = choice.kind { return kind }
    if filesPlaying { return .files }
    let other = SourceKind(app: systemApp)
    if systemPlaying { return other }
    if filesLoaded && (current == .files || systemApp == nil) { return .files }
    return other
}

func clock(_ seconds: Double) -> String {
    let s = Int(max(0, seconds.isFinite ? min(seconds, 359_999) : 0))
    return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}
