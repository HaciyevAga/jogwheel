import AudioToolbox
import AVFoundation
import AppKit
import ImageIO
import Observation

nonisolated struct Track: Codable, Hashable, Sendable {
    var path: String
    var modified: Double
    var title: String
    var artist: String
    var album: String
    var number: Int
    var duration: Double
    /// Empty when the file has none. Nil when an earlier version of the app read the file and didn't look: `scan` then reads it again.
    var genre: String?
    var composer: String?
}

/// An album, or one artist's part of it.
nonisolated struct Album: Hashable, Sendable {
    let name: String
    /// In the order of the album.
    let songs: [Track]
    let artist: String
    static let various = "Various Artists", unknown = "Unknown album"

    init(name: String, songs: [Track]) {
        self.name = name
        self.songs = songs.sorted { ($0.number, $0.path) < ($1.number, $1.path) }
        artist = Set(songs.map(\.artist)).count > 1 ? Self.various : songs.first?.artist ?? ""
    }

    /// Sorted by name.
    static func all(in songs: some Sequence<Track>) -> [Album] {
        byName(Dictionary(grouping: songs, by: \.album).map(Album.init), \.name)
    }
}

/// Tags and cover art, read by macOS itself.
nonisolated enum AudioTags {
    static let extensions: Set<String> = ["mp3", "m4a", "aac", "alac", "flac", "wav", "aif", "aiff", "m4b"]

    private static func open<T>(_ url: URL, _ body: (AudioFileID) -> T?) -> T? {
        var file: AudioFileID?
        guard AudioFileOpenURL(url as CFURL, .readPermission, 0, &file) == noErr, let file else { return nil }
        defer { AudioFileClose(file) }
        return body(file)
    }

    private static func object<T: AnyObject>(_ file: AudioFileID, _ property: AudioFilePropertyID, as type: T.Type) -> T? {
        var size = UInt32(MemoryLayout<Unmanaged<AnyObject>?>.size)
        var value: Unmanaged<AnyObject>?
        guard AudioFileGetProperty(file, property, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as? T
    }

    static func track(at url: URL, modified: Double) -> Track? {
        open(url) { file in
            let tags = object(file, kAudioFilePropertyInfoDictionary, as: NSDictionary.self) as? [String: Any] ?? [:]
            func text(_ key: String) -> String? {
                (tags[key] as? String).map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)) }.flatMap { $0.isEmpty ? nil : $0 }
            }
            var seconds = 0.0, size = UInt32(MemoryLayout<Double>.size)
            AudioFileGetProperty(file, kAudioFilePropertyEstimatedDuration, &size, &seconds)
            return Track(path: url.path, modified: modified,
                         title: text(kAFInfoDictionary_Title) ?? url.deletingPathExtension().lastPathComponent,
                         artist: text(kAFInfoDictionary_Artist) ?? "Unknown artist",
                         album: text(kAFInfoDictionary_Album) ?? Album.unknown,
                         // Often written as "3/12".
                         number: Int((text(kAFInfoDictionary_TrackNumber) ?? "").prefix { $0.isNumber }) ?? 0,
                         duration: seconds.isFinite ? seconds : 0,
                         genre: text(kAFInfoDictionary_Genre) ?? "", composer: text(kAFInfoDictionary_Composer) ?? "")
        }
    }

    /// The cover inside the file, or a cover image next to it.
    static func artwork(path: String) async -> Data? {
        let url = URL(fileURLWithPath: path)
        // ponytail: macOS doesn't expose covers embedded in FLAC files; parse the PICTURE block if people miss it.
        if let tags = try? await AVURLAsset(url: url).load(.commonMetadata),
           let cover = AVMetadataItem.metadataItems(from: tags, filteredByIdentifier: .commonIdentifierArtwork).first,
           let data = try? await cover.load(.dataValue) { return data }
        let names = ["cover.jpg", "folder.jpg", "cover.png", "folder.png"]  // Mac disks ignore case by default
        return names.lazy.compactMap { try? Data(contentsOf: url.deletingLastPathComponent().appending(path: $0)) }.first
    }

    /// The cover, by default at the size of a row in the album lists. It is decoded here, so that drawing it costs nothing.
    static func smallCover(path: String, side: Int = 80) async -> CGImage? {
        guard let data = await artwork(path: path), let picture = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: side, kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(picture, 0, options as CFDictionary)
    }

    /// Rereads only files that changed since `known`.
    static func scan(_ folders: [URL], known: [String: Track]) -> [Track] {
        var found: [String: Track] = [:]
        for folder in folders {
            let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
            guard let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in files where extensions.contains(url.pathExtension.lowercased()) {
                guard let info = try? url.resourceValues(forKeys: Set(keys)), info.isRegularFile == true else { continue }
                let modified = info.contentModificationDate?.timeIntervalSince1970 ?? 0
                if let old = known[url.path], old.modified == modified, old.genre != nil { found[url.path] = old }
                else if let track = track(at: url, modified: modified) { found[url.path] = track }
            }
        }
        return Array(found.values)
    }
}

/// The covers in the album lists, kept once they have been on the screen.
@Observable final class SmallCovers {
    /// An album without a cover is remembered as nil.
    // ponytail: never emptied. A cover takes 25 KB, so a thousand albums take 25 MB; use NSCache if that gets too much.
    private(set) var images: [Track: NSImage?] = [:]
    @ObservationIgnored private var loading: Set<Track> = []

    func load(_ song: Track) async {
        guard images[song] == nil, loading.insert(song).inserted else { return }
        let small = await Task.detached(priority: .userInitiated) { await AudioTags.smallCover(path: song.path) }.value
        loading.remove(song)
        images.updateValue(small.map { NSImage(cgImage: $0, size: .zero) }, forKey: song)
    }
}

/// The folders the user picked and the songs inside them.
@Observable final class MusicLibrary {
    private(set) var songs: [Track] = []
    /// Not among the songs, artists and albums.
    private(set) var books: [Track] = []
    var isEmpty: Bool { songs.isEmpty && books.isEmpty }
    private(set) var artists: [String] = []
    private(set) var albums: [Album] = []
    private(set) var lists = LibraryLists()
    private(set) var folders: [URL] = []
    private(set) var isScanning = false
    @ObservationIgnored private var scanAgain = false

    @ObservationIgnored private let cache: URL
    init(cache: URL = .applicationSupportDirectory.appending(path: "Jogwheel/library.json")) { self.cache = cache }

    /// What lets the app open each folder again after a restart. An entry stays when its folder won't open: the drive may only be unplugged.
    private var saved: [Data] {
        get { UserDefaults.standard.array(forKey: "folders") as? [Data] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: "folders") }
    }
    private static func bookmark(_ folder: URL) -> Data? { try? folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) }

    /// Reopens the folders the user allowed earlier. Returns how many couldn't be opened.
    func restore() -> Int {
        let before = saved
        let now = before.map { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale), url.startAccessingSecurityScopedResource() else { return data }
            folders.append(url)
            return stale ? Self.bookmark(url) ?? data : data
        }
        if now != before { saved = now }
        if !folders.isEmpty, let data = try? Data(contentsOf: cache), let tracks = try? JSONDecoder().decode([Track].self, from: data) { show(tracks) }
        rescan()
        return before.count - folders.count
    }

    func add(_ urls: [URL]) {
        let new = urls.filter { !folders.contains($0) }
        folders += new
        // One that was missing and is picked again replaces its old entry.
        saved = saved.filter { data in
            let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
            return !new.contains { $0.path == path }
        } + new.compactMap(Self.bookmark)
        rescan()
    }

    func removeAll() {
        folders.forEach { $0.stopAccessingSecurityScopedResource() }
        folders = []
        UserDefaults.standard.removeObject(forKey: "folders")
        try? FileManager.default.removeItem(at: cache)
        show([])
    }

    func rescan() {
        guard !isScanning else { scanAgain = true; return }
        guard !folders.isEmpty else { return }
        isScanning = true
        let folders = folders, known = Dictionary((songs + books).map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        Task {
            let found = await Task.detached(priority: .utility) { AudioTags.scan(folders, known: known) }.value
            isScanning = false
            if folders == self.folders {
                show(found)
                try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? JSONEncoder().encode(found).write(to: cache, options: .atomic)
            }
            if scanAgain || folders != self.folders { scanAgain = false; rescan() }
        }
    }

    func show(_ all: [Track]) {
        books = byName(all.filter(\.isBook), \.title)
        let tracks = all.filter { !$0.isBook }
        songs = byName(tracks, \.title)
        artists = byName(Set(tracks.lazy.map(\.artist)), \.self)
        albums = Album.all(in: tracks)
        lists = LibraryLists(songs, artists, albums)
    }

    func albums(by artist: String) -> [Album] { Album.all(in: songs.lazy.filter { $0.artist == artist }) }

    func songs(on album: String, by artist: String?) -> [Track] {
        Album(name: album, songs: songs.filter { $0.album == album && (artist == nil || $0.artist == artist) }).songs
    }
}
