import Foundation
import Observation

/// What a folder is picked for.
nonisolated enum FileKind: String, Sendable {
    case videos, photos, notes

    static let videoExtensions: Set = ["mp4", "m4v", "mov", "qt", "3gp", "3g2"]
    var extensions: Set<String> {
        switch self {
        case .videos: Self.videoExtensions
        // Cameras put videos between the photos, and so does the iPod.
        case .photos: Self.videoExtensions.union(["jpg", "jpeg", "heic", "heif", "png", "tif", "tiff", "gif", "bmp", "webp", "avif"])
        case .notes: ["txt"]
        }
    }
}

nonisolated struct FoundFile: Hashable, Sendable {
    let path: String
    /// The folders between the picked one and the file.
    let folders: [String]

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }
    var isVideo: Bool { FileKind.videoExtensions.contains((path as NSString).pathExtension.lowercased()) }
}

/// The files of one kind in the folder the user picked for them. Looked for each time their menu opens, so nothing is read before that.
@Observable final class FileLibrary {
    let kind: FileKind
    let folders: PickedFolders
    private(set) var files: [FoundFile] = []
    /// Photos only.
    private(set) var albums: [PhotoAlbum] = []
    private(set) var isScanning = false

    init(_ kind: FileKind) {
        self.kind = kind
        folders = PickedFolders(key: "\(kind)Folder")
    }

    func pick(_ folder: URL) {
        folders.replace(with: folder)
        show([])
        refresh()
    }

    func forget() {
        folders.removeAll()
        show([])
    }

    func refresh() {
        guard !isScanning else { return }
        // Its drive may be back. Waiting for a server would hold up the wheel.
        if folders.open.isEmpty { folders.restore(mounting: false) }
        guard let folder = folders.open.first else { return }
        isScanning = true
        Task { [kind] in
            let found = await Task.detached(priority: .userInitiated) { Self.scan(folder, for: kind.extensions) }.value
            isScanning = false
            // Another folder was picked meanwhile.
            guard folder == folders.open.first else { return refresh() }
            if found == nil { folders.close() }
            if files != found ?? [] { show(found ?? []) }
        }
    }

    func show(_ files: [FoundFile]) {
        self.files = files
        if kind == .photos { albums = PhotoAlbum.all(in: files) }
    }

    /// Sorted by folder and name. Nil if the folder is gone.
    nonisolated static func scan(_ folder: URL, for extensions: Set<String>) -> [FoundFile]? {
        guard (try? folder.checkResourceIsReachable()) == true,
              let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return nil }
        var found: [FoundFile] = []
        for case let url as URL in files where extensions.contains(url.pathExtension.lowercased()) {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            found.append(FoundFile(path: url.path, folders: Array(url.pathComponents.dropLast().suffix(files.level - 1))))
        }
        return found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// What one folder shows: the folders that lead to more files, then its own files.
    func contents(of folder: [String]) -> (folders: [String], files: [FoundFile]) {
        let inside = files.filter { $0.folders.starts(with: folder) }
        var seen: Set<String> = []
        return (inside.compactMap { $0.folders.count > folder.count && seen.insert($0.folders[folder.count]).inserted ? $0.folders[folder.count] : nil },
                inside.filter { $0.folders.count == folder.count })
    }
}
