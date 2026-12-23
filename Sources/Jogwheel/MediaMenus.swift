import SwiftUI

/// The screens for videos, photos and notes, and the settings of the screen itself. Each is a `Screen` too, as `.media(…)`.
nonisolated enum Media: Hashable, Sendable {
    /// A folder inside the picked one. The picked one itself is empty here.
    case videos([String])
    case video, videoSettings
    case brightness, backlight

    var title: String {
        switch self {
        case .videos(let folder): folder.last ?? "Videos"
        case .video: "Video"
        case .videoSettings: "Settings"
        case .brightness: "Brightness"
        case .backlight: "Backlight"
        }
    }

    /// A picture that fills the whole screen, without a title.
    var isFullScreen: Bool { self == .video }
}

/// What the media screens show and play.
@Observable final class MediaCenter {
    let videos = FileLibrary(.videos)
    let video = VideoPlayback()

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
        case .video, .brightness: return []
        case .videos(let folder):
            let (folders, files) = media.videos.contents(of: folder)
            return folders.map { name in Row(title: name, opens: true) { [self] in open(.media(.videos(folder + [name]))) } }
                + files.map { file in Row(title: file.name) { [self] in play(file, among: files) } }
                + (folder.isEmpty ? [settings(for: media.videos, .videoSettings)] : [])
        case .videoSettings:
            return [Row(title: "Fit to Screen", detail: media.video.fitsToScreen ? "On" : "Off") { [media] in media.video.fitsToScreen.toggle() }] + folderRows(for: media.videos)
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
        default: return nil
        }
    }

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
        case .brightness: BrightnessView(model: model)
        default: MenuView(model: model)
        }
    }
}
