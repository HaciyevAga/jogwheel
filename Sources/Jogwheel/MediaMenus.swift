import SwiftUI

/// The screens for videos, photos and notes, and the settings of the screen itself. Each is a `Screen` too, as `.media(…)`.
nonisolated enum Media: Hashable, Sendable {
    /// A folder inside the picked one. The picked one itself is empty here.
    case videos([String])
    case video, videoSettings
    /// An album's name, or nil for all photos.
    case photos, album(String?), photo(String?), photoSettings, slideTime, slideMusic, transitions
    case notes([String]), note(FoundFile)
    /// The viewfinder, and what was recorded with it.
    case camera, cameraRoll
    case brightness, backlight

    var title: String {
        switch self {
        case .videos(let folder): folder.last ?? "Videos"
        case .video: "Video"
        case .videoSettings, .photoSettings: "Settings"
        case .photos: "Photos"
        case .slideTime: "Time Per Slide"
        case .slideMusic: "Music"
        case .transitions: "Transitions"
        case .album(let name), .photo(let name): name ?? "All Photos"
        case .notes(let folder): folder.last ?? "Notes"
        case .note(let file): file.name
        case .camera: "Video Camera"
        case .cameraRoll: "Camera Roll"
        case .brightness: "Brightness"
        case .backlight: "Backlight"
        }
    }

    /// A picture that fills the whole screen, without a title.
    var isFullScreen: Bool {
        switch self {
        case .video, .photo, .camera: true
        default: false
        }
    }

    /// Rows on one screen, or thumbnails.
    var fits: Int {
        switch self {
        case .album: PhotoGrid.columns * PhotoGrid.lines
        case .photo, .note: 1
        default: 8
        }
    }
    var columns: Int { if case .album = self { PhotoGrid.columns } else { 1 } }
}

/// What the media screens show and play.
@Observable final class MediaCenter {
    let videos = FileLibrary(.videos), photos = FileLibrary(.photos), notes = FileLibrary(.notes)
    let video = VideoPlayback(), camera = VideoCamera()
    /// Three screens of thumbnails and more: 10 MB. The large ones are as wide as the screen, on a sharp display: 5 MB.
    let thumbnails = PhotoPictures(side: 100, keeping: 300), large = PhotoPictures(side: 452, keeping: 8)
    let show: PhotoShow
    let note = NoteReader()

    private(set) var bar: MediaBar?
    @ObservationIgnored private var barTimer: Task<Void, Never>?
    /// Music that goes on after the video.
    @ObservationIgnored var musicWaits = false

    init() { show = PhotoShow(pictures: large) }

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
        media.video.onEnd = { [weak self] in
            self?.leave(.video)
            // A slideshow waited for it.
            if self?.media.show.isPlaying == true { self?.media.show.step(1) }
        }
        media.video.onProblem = { [weak self] in self?.leave(.video); self?.show("This video won't play.") }
        media.show.onMove = { [weak self] in self?.move(to: $0) }
        media.show.onEnd = { [weak self] in self?.leavePhoto() }
        backlight.isNeeded = { [media, extras] in media.video.isPlaying || media.show.isPlaying || media.camera.isOpen || extras.needsLight }
    }

    // MARK: Menus

    func rows(for screen: Media) -> [Row] {
        switch screen {
        case .video, .camera, .brightness, .album, .photo, .note: return []
        case .cameraRoll: return clipRows
        case .videos(let folder):
            let (folders, files) = media.videos.contents(of: folder)
            let recordings = showsRecordings(in: folder) ? [Row(title: "Camera Videos", opens: true) { [self] in open(.media(.cameraRoll)) }] : []
            return recordings + folders.map { name in Row(title: name, opens: true) { [self] in open(.media(.videos(folder + [name]))) } }
                + files.map { file in Row(title: file.name) { [self] in play(file, among: files) } }
                + (folder.isEmpty ? [settings(for: media.videos, .videoSettings)] : [])
        case .videoSettings:
            return [Row(title: "Fit to Screen", detail: media.video.fitsToScreen ? "On" : "Off") { [media] in media.video.fitsToScreen.toggle() }] + folderRows(for: media.videos)
        case .photos:
            let albums = media.photos.albums.map { album in
                Row(title: album.name ?? "All Photos", detail: album.photos.count.formatted(), opens: true) { [self] in open(.media(.album(album.name))) }
            }
            return albums.prefix(1) + [settings(for: media.photos, .photoSettings)] + albums.dropFirst()
        case .photoSettings:
            let show = media.show
            return [Row(title: "Time Per Slide", detail: "\(show.time) Seconds", opens: true) { [self] in open(.media(.slideTime)) },
                    Row(title: "Music", detail: show.music.title, opens: true) { [self] in open(.media(.slideMusic)); loadPlaylists() },
                    Row(title: "Repeat", detail: show.repeats ? "On" : "Off") { show.repeats.toggle() },
                    Row(title: "Shuffle Photos", detail: show.shuffles ? "On" : "Off") { show.shuffles.toggle() },
                    Row(title: "Transitions", detail: show.transition.title, opens: true) { [self] in open(.media(.transitions)) }] + folderRows(for: media.photos)
        case .slideTime: return PhotoShow.times.map { time in Row(title: "\(time) Seconds", detail: time == media.show.time ? "✓" : "") { [media] in media.show.time = time } }
        case .slideMusic: return slideMusicRows
        case .transitions: return SlideTransition.allCases.map { kind in Row(title: kind.title, detail: kind == media.show.transition ? "✓" : "") { [media] in media.show.transition = kind } }
        case .notes(let folder):
            let (folders, files) = media.notes.contents(of: folder)
            return folders.map { name in Row(title: name, opens: true) { [self] in open(.media(.notes(folder + [name]))) } }
                + files.map { file in Row(title: file.name, opens: true) { [self] in open(.media(.note(file))); media.note.open(file, in: typeface, on: layout) } }
                + (!folder.isEmpty ? [] : hasFolder(media.notes) ? folderRows(for: media.notes) : [chooseRow(for: media.notes)])
        case .backlight:
            return Backlight.times.map { time in Row(title: Backlight.title(time), detail: time == backlight.time ? "✓" : "") { [self] in backlight.time = time } }
        }
    }

    /// Above the folders in Videos.
    private func showsRecordings(in folder: [String]) -> Bool { folder.isEmpty && player.isTall && !media.camera.clips.isEmpty }

    /// The last row of a menu. Without a folder there is nothing to set yet.
    private func settings(for library: FileLibrary, _ screen: Media) -> Row {
        hasFolder(library) ? Row(title: "Settings", opens: true) { [self] in open(.media(screen)) } : chooseRow(for: library)
    }
    private func hasFolder(_ library: FileLibrary) -> Bool { !library.folders.open.isEmpty || library.folders.missing > 0 }
    private func chooseRow(for library: FileLibrary) -> Row { Row(title: "Choose Folder…") { [self] in chooseMediaFolder(library) } }

    private func folderRows(for library: FileLibrary) -> [Row] {
        [Row(title: "Change Folder…") { [self] in chooseMediaFolder(library) },
         Row(title: "Forget Folder") { [self] in
            library.forget()
            // Notes have no settings to go back from.
            if library.kind != .notes { back() }
            move(to: 0)
            show("Folder forgotten. Your files weren't touched.")
         }]
    }

    /// Text shown under a short or empty list.
    func note(for screen: Media) -> String? {
        switch screen {
        case .videos([]) where media.videos.files.isEmpty: note(for: media.videos, "Choose a folder of videos to watch them here.")
        case .photos where media.photos.albums.isEmpty: note(for: media.photos, "Choose a folder of photos to see them here. Folders inside it become albums.")
        case .cameraRoll: clipNote
        case .transitions where NSWorkspace.shared.accessibilityDisplayShouldReduceMotion: "Reduce Motion is on in System Settings, so they all fade."
        case .notes([]) where media.notes.files.isEmpty: note(for: media.notes, "Choose a folder of text files (.txt) to read them here.")
        default: nil
        }
    }
    private func note(for library: FileLibrary, _ hint: String) -> String {
        library.folders.missing > 0 ? "Your folder isn't available. Reconnect its drive, or change the folder\(library.kind == .notes ? "" : " in Settings")."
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
        case (.camera, .select), (.camera, .playPause):
            if media.camera.state == .idle { pausePlaying() }  // or it would be recorded too
            media.camera.startOrStop()
        case (.camera, .next), (.camera, .previous): break
        case (.cameraRoll, .playPause): highlighted?.action()
        case (.album(let name), .select):
            let i = path.selected
            open(.media(.photo(name)))
            move(to: i)
        case (.photo, .menu): leavePhoto()
        case (.photo, .select) where media.show.isOn: media.show(media.bar == .brightness ? nil : .brightness)
        case (.photo, .select), (.photo, .playPause), (.album, .playPause):
            if let photo, photo.isVideo { play(photo, among: [photo]) }
            else if media.show.isOn { toggleShow() }
            else if let album { startShow(of: album.name, at: path.selected) }
        case (.photos, .playPause):
            // Settings stands between all photos and the albums.
            let i = path.selected, albums = media.photos.albums
            guard i != 1, albums.indices.contains(max(0, i - 1)) else { return false }
            startShow(of: albums[max(0, i - 1)].name, at: nil)
        case (.photo, .next) where media.show.isOn: media.show.step(1)
        case (.photo, .previous) where media.show.isOn: media.show.step(-1)
        case (.album, .next), (.photo, .next): move(to: path.selected + path.fits)
        case (.album, .previous), (.photo, .previous): move(to: path.selected - path.fits)
        case (.videos(let folder), .playPause):
            // Play works like the centre button on a video. On other rows it is the music's.
            let (folders, files) = media.videos.contents(of: folder), i = path.selected - (showsRecordings(in: folder) ? 1 : 0) - folders.count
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
        case (.media(.photo), .next) where media.show.isOn, (.media(.photo), .previous) where media.show.isOn, (.media(.camera), .next), (.media(.camera), .previous): return false
        case (.media(.album), .next), (.media(.photo), .next):
            move(to: count - 1)
            return true
        case (.media(.album), .previous), (.media(.photo), .previous):
            move(to: 0)
            return true
        default: return nil
        }
    }

    /// What the wheel moves through, if that isn't rows.
    var mediaCount: Int? {
        if case .media(.note) = path.screen { return max(1, media.note.lines.count - NoteView.fits(layout) + 1) }
        return album?.photos.count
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

    /// Back to the thumbnails, with the photo just seen highlighted.
    private func leavePhoto() {
        guard case .media(.photo) = path.screen else { return }
        let i = path.selected
        back()
        if case .media(.album) = path.screen { move(to: i) }
    }

    // MARK: Wheel

    /// Whether the wheel changed something, or nil if it moves through a list here.
    func mediaTurns(_ steps: Int) -> Bool? {
        switch path.screen {
        case .media(.brightness): return backlight.turn(steps)
        case .media(.camera): return false
        case .media(.photo) where !media.show.isOn: return nil
        case .media(.video), .media(.photo):
            let bar = media.bar ?? .volume
            // Not every app that plays music has a volume here.
            if bar == .volume, mediaVolume == nil { return false }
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
    var mediaVolumeLimit: Int { path.screen == .media(.video) || active == .files ? files.volumeLimit : 100 }

    private func turnVolume(_ steps: Int) -> Bool {
        guard let before = mediaVolume else { return false }
        let wanted = max(0, min(mediaVolumeLimit, before + steps * 3))
        if path.screen == .media(.video) { files.setVolume(wanted); media.video.setVolume(wanted) } else { source.setVolume(wanted) }
        return wanted != before
    }

    func play(_ file: FoundFile, among others: [FoundFile]) {
        if pauseMusic() { media.musicWaits = true }
        media.show(nil)
        media.video.play(file, among: others, volume: files.volume ?? 70)
        open(.media(.video))
    }

    /// Goes back, if the screen is still there.
    private func leave(_ screen: Media) { if path.screen == .media(screen) { back() } }

    /// Called whenever the user has moved on, whichever way that was.
    func mediaMoved() {
        let films = path.screen == .media(.camera)
        if films != media.camera.isOpen { if films { media.camera.open() } else { media.camera.close() } }
        if media.video.file != nil, !path.stack.contains(.media(.video)) {
            media.video.stop()
            media.show(nil)
            if media.musicWaits { media.musicWaits = false; resumeMusic() }
            backlight.light()
        }
        if media.show.isOn, !path.stack.contains(where: { if case .media(.photo) = $0 { true } else { false } }) {
            media.show.stop()
            media.show(nil)
            backlight.light()
        }
    }
}

struct MediaView: View {
    let model: PlayerModel, screen: Media

    var body: some View {
        switch screen {
        case .video: VideoView(model: model)
        case .camera: CameraView(model: model)
        case .album: if let album = model.album { PhotoGrid(model: model, album: album) }
        case .photo: if let album = model.album { PhotoView(model: model, album: album) }
        case .note: NoteView(model: model)
        case .brightness: BrightnessView(model: model)
        default: MenuView(model: model)
        }
    }
}
