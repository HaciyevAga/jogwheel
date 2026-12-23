import Foundation
import Observation

/// Folders the user picked, which open again after a restart. Jogwheel can only read them.
@Observable final class PickedFolders {
    private(set) var open: [URL] = []
    /// How many couldn't be opened.
    private(set) var missing = 0
    @ObservationIgnored private let key: String
    init(key: String) { self.key = key }

    /// What lets the app open each folder again after a restart. An entry stays when its folder won't open: the drive may only be unplugged.
    private var saved: [Data] {
        get { UserDefaults.standard.array(forKey: key) as? [Data] ?? [] }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
    private static func bookmark(_ folder: URL) -> Data? { try? folder.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess]) }

    private func isOpen(_ folder: URL) -> Bool { open.contains { $0.path == folder.path } }

    /// Opens the folders the user allowed earlier, or those that were missing then. Without `mounting`, it never waits for a server.
    func restore(mounting: Bool = true) {
        let before = saved
        missing = 0
        let now = before.map { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: mounting ? .withSecurityScope : [.withSecurityScope, .withoutMounting, .withoutUI], bookmarkDataIsStale: &stale) else { missing += 1; return data }
            if isOpen(url) { return data }
            guard url.startAccessingSecurityScopedResource() else { missing += 1; return data }
            open.append(url)
            return stale ? Self.bookmark(url) ?? data : data
        }
        if now != before { saved = now }
    }

    func add(_ urls: [URL]) {
        let new = urls.filter { !isOpen($0) }
        open += new
        // One that was missing and is picked again replaces its old entry.
        let others = saved.filter { data in
            let path = URL.resourceValues(forKeys: [.pathKey], fromBookmarkData: data)?.path
            return !new.contains { $0.path == path }
        }
        missing = max(0, missing - (saved.count - others.count))
        saved = others + new.compactMap(Self.bookmark)
    }

    func replace(with folder: URL) {
        removeAll()
        add([folder])
    }

    /// Their drive has gone. `restore` opens them again once it is back.
    func close() {
        missing += open.count
        open.forEach { $0.stopAccessingSecurityScopedResource() }
        open = []
    }

    func removeAll() {
        close()
        missing = 0
        UserDefaults.standard.removeObject(forKey: key)
    }
}
