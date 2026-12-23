import SwiftUI

/// The screens for videos, photos and notes, and the settings of the screen itself. Each is a `Screen` too, as `.media(…)`.
nonisolated enum Media: Hashable, Sendable {
    /// A folder inside the picked one. The picked one itself is empty here.
    case videos([String])
    case video, videoSettings
    /// An album's name, or nil for all photos.
    case photos, album(String?), photo(String?), photoSettings
    case brightness, backlight

    var title: String {
        switch self {
        case .videos(let folder): folder.last ?? "Videos"
        case .video: "Video"
        case .videoSettings, .photoSettings: "Settings"
        case .photos: "Photos"
        case .album(let name), .photo(let name): name ?? "All Photos"
        case .brightness: "Brightness"
        case .backlight: "Backlight"
        }
    }

    /// A picture that fills the whole screen, without a title.
    var isFullScreen: Bool {
        switch self {
        case .video, .photo: true
        default: false
        }
    }

    /// Rows on one screen, or thumbnails.
    var fits: Int {
        switch self {
        case .album: PhotoGrid.columns * PhotoGrid.lines
        case .photo: 1
        default: 8
        }
    }
    var columns: Int { if case .album = self { PhotoGrid.columns } else { 1 } }
}

/// What the media screens show and play.
@Observable final class MediaCenter {
    let videos = FileLibrary(.videos), photos = FileLibrary(.photos)
    let video = VideoPlayback()
    /// Three screens of thumbnails and more: 10 MB. The large ones are as wide as the screen, on a sharp display: 5 MB.
    let thumbnails = PhotoPictures(side: 100, keeping: 300), large = PhotoPictures(side: 452, keeping: 8)

    private(set) var bar: MediaBar?
    @ObservationIgnored private var barTimer: Task<Void, Never>?
    /// Music that goes on after the video.
    @ObservationIgnored var musicWaits = false

    /// Goes away by itself once the wheel rests.
    func show(_ bar: MediaBar?) {
        self.bar = bar
        barTimer?.cancel()
        guard let bar else { return }
        barTimer = Task { try? await Task.sleep(for: .seconds(bar == .volume ? 2 : 5)); if !Task.isCancelled { self.bar = nil } }
    }
}

extension PlayerModel {
    /// Called once, by init.
    func connectMedia() {
        media.video.onEnd = { [weak self] in self?.leave(.video) }
        media.video.onProblem = { [weak self] in self?.leave(.video); self?.show("This video won't play.") }
        backlight.isNeeded = { [media] in media.video.isPlaying }
    }

    // MARK: Menus

    func rows(for screen: Media) -> [Row] {
        switch screen {
        case .video, .brightness, .album, .photo: return []
        case .videos(let folder):
            let (folders, files) = media.videos.contents(of: folder)
            return folders.map { name in Row(title: name, opens: true) { [self] in open(.media(.videos(folder + [name]))) } }
                + files.map { file in Row(title: file.name) { [self] in play(file, among: files) } }
                + (folder.isEmpty ? [settings(for: media.videos, .videoSettings)] : [])
        case .videoSettings:
            return [Row(title: "Fit to Screen", detail: media.video.fitsToScreen ? "On" : "Off") { [media] in media.video.fitsToScreen.toggle() }] + folderRows(for: media.videos)
        case .photos:
            let albums = media.photos.albums.map { album in
                Row(title: album.name ?? "All Photos", detail: album.photos.count.formatted(), opens: true) { [self] in open(.media(.album(album.name))) }
            }
            return albums.prefix(1) + [settings(for: media.photos, .photoSettings)] + albums.dropFirst()
        case .photoSettings: return folderRows(for: media.photos)
        case .backlight:
            return Backlight.times.map { time in Row(title: Backlight.title(time), detail: time == backlight.time ? "✓" : "") { [self] in backlight.time = time } }
        }
    }

    /// The last row of a menu. Without a folder there is nothing to set yet.
    private func settings(for library: FileLibrary, _ screen: Media) -> Row {
        library.folders.open.isEmpty && library.folders.missing == 0 ? Row(title: "Choose Folder…") { [self] in chooseMediaFolder(library) }
            : Row(title: "Settings", opens: true) { [self] in open(.media(screen)) }
    }

    private func folderRows(for library: FileLibrary) -> [Row] {
        [Row(title: "Change Folder…") { [self] in chooseMediaFolder(library) },
         Row(title: "Forget Folder") { [self] in
            library.forget()
            back()
            show("Folder forgotten. Your files weren't touched.")
         }]
    }

    /// Text shown under a short or empty list.
    func note(for screen: Media) -> String? {
        switch screen {
        case .videos([]) where media.videos.files.isEmpty: note(for: media.videos, "Choose a folder of videos to watch them here.")
        case .photos where media.photos.albums.isEmpty: note(for: media.photos, "Choose a folder of photos to see them here. Folders inside it become albums.")
        default: nil
        }
    }
    private func note(for library: FileLibrary, _ hint: String) -> String {
        library.folders.missing > 0 ? "Your folder isn't available. Reconnect its drive, or change the folder in Settings."
            : library.folders.open.isEmpty ? hint : library.isScanning ? "Looking for your \(library.kind)…" : "No \(library.kind) found in your folder."
    }

    // MARK: Buttons

    /// Whether the button did something that it does only here.
    func mediaTakes(_ button: WheelButton) -> Bool {
        guard case .media(let screen) = path.screen else { return false }
        switch (screen, button) {
        case (.video, .select):
            // On the original, too, pressing on leads to the brightness.
            media.show(media.bar == .position ? .brightness : media.bar == .brightness ? nil : .position)
        case (.video, .playPause): media.video.playPause()
        case (.video, .next): media.video.skip(1, volume: files.volume ?? 70)
        case (.video, .previous): media.video.skip(-1, volume: files.volume ?? 70)
        case (.album(let name), .select):
            let i = path.selected
            open(.media(.photo(name)))
            move(to: i)
        case (.photo, .menu):
            let i = path.selected
            back()
            move(to: i)
        case (.photo, .select), (.photo, .playPause), (.album, .playPause):
            guard let photo, photo.isVideo else { return false }
            play(photo, among: [photo])
        case (.album, .next), (.photo, .next): move(to: path.selected + path.fits)
        case (.album, .previous), (.photo, .previous): move(to: path.selected - path.fits)
        case (.videos(let folder), .playPause):
            // Play works like the centre button on a video. On other rows it is the music's.
            let (folders, files) = media.videos.contents(of: folder), i = path.selected - folders.count
            guard files.indices.contains(i) else { return false }
            play(files[i], among: files)
        default: return false
        }
        return true
    }

    /// Whether keeping the button down did something, or nil if it does here what it does everywhere.
    func mediaHolds(_ button: WheelButton) -> Bool? {
        switch (path.screen, button) {
        case (.media(.video), .next), (.media(.video), .previous):
            media.show(.position)
            return media.video.scrub(button == .next ? 1 : -1)
        case (.media(.album), .next), (.media(.photo), .next):
            move(to: count - 1)
            return true
        case (.media(.album), .previous), (.media(.photo), .previous):
            move(to: 0)
            return true
        default: return nil
        }
    }

    // MARK: Photos

    /// The album on the screen.
    var album: PhotoAlbum? {
        switch path.screen {
        case .media(.album(let name)), .media(.photo(let name)): media.photos.albums.first { $0.name == name }
        default: nil
        }
    }
    /// The photo on the screen, or the highlighted one.
    var photo: FoundFile? { album.flatMap { $0.photos.indices.contains(path.selected) ? $0.photos[path.selected] : nil } }

    // MARK: Wheel

    /// Whether the wheel changed something, or nil if it moves through a list here.
    func mediaTurns(_ steps: Int) -> Bool? {
        switch path.screen {
        case .media(.brightness): return backlight.turn(steps)
        case .media(.video):
            let bar = media.bar ?? .volume
            media.show(bar)
            return switch bar {
            case .volume: turnVolume(steps)
            case .position: media.video.scrub(steps)
            case .brightness: backlight.turn(steps)
            }
        default: return nil
        }
    }

    // MARK: Playing

    /// A video is as loud as the user's own files.
    var mediaVolume: Int? { path.screen == .media(.video) ? files.volume : volume }

    private func turnVolume(_ steps: Int) -> Bool {
        guard let before = mediaVolume else { return false }
        let wanted = max(0, min(100, before + steps * 3))
        if path.screen == .media(.video) { files.setVolume(wanted); media.video.setVolume(files.volume ?? wanted) } else { source.setVolume(wanted) }
        return wanted != before
    }

    private func play(_ file: FoundFile, among others: [FoundFile]) {
        if pauseMusic() { media.musicWaits = true }
        media.show(nil)
        media.video.play(file, among: others, volume: files.volume ?? 70)
        open(.media(.video))
    }

    /// Goes back, if the screen is still there.
    private func leave(_ screen: Media) { if path.screen == .media(screen) { back() } }

    /// Called whenever the user has moved on, whichever way that was.
    func mediaMoved() {
        if media.video.file != nil, !path.stack.contains(.media(.video)) {
            media.video.stop()
            media.show(nil)
            if media.musicWaits { media.musicWaits = false; resumeMusic() }
            backlight.light()
        }
    }
}

struct MediaView: View {
    let model: PlayerModel, screen: Media

    var body: some View {
        switch screen {
        case .video: VideoView(model: model)
        case .album: if let album = model.album { PhotoGrid(model: model, album: album) }
        case .photo: if let album = model.album { PhotoView(model: model, album: album) }
        case .brightness: BrightnessView(model: model)
        default: MenuView(model: model)
        }
    }
}
