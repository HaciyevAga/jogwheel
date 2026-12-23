import Foundation
import MediaPlayer
import Observation

nonisolated enum RepeatMode: String, CaseIterable, Sendable {
    case off, all, one
    var title: String { rawValue.capitalized }
    var following: RepeatMode { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }
}

nonisolated enum ShuffleMode: String, CaseIterable, Sendable {
    case off, songs, albums
    var title: String { rawValue.capitalized }
    var following: ShuffleMode { Self.allCases[(Self.allCases.firstIndex(of: self)! + 1) % Self.allCases.count] }

    /// Earlier versions saved only on or off.
    init(saved: Any?) { self = (saved as? String).flatMap(Self.init) ?? (saved as? Bool == true ? .songs : .off) }
}

/// The play order. `tracks` is what plays; `original` lets shuffle be undone.
nonisolated struct PlayQueue: Sendable {
    private var original: [Track]
    private(set) var tracks: [Track]
    private(set) var index: Int

    /// Without a start, the whole list plays: from its first song, or from a random one when shuffled.
    init?(_ list: [Track], startAt start: Int? = nil, shuffle: ShuffleMode, albums: [Album] = []) {
        guard let start = start ?? (shuffle == .songs ? list.indices.randomElement() : 0), list.indices.contains(start) else { return nil }
        original = list
        tracks = list
        index = start
        setShuffle(shuffle, albums: albums)
    }

    var current: Track { tracks[index] }
    /// What plays after the current song, or the first again after the last.
    var upcoming: Track { tracks[(index + 1) % tracks.count] }

    /// The current song stays. `albums` is the whole library, which Albums plays on into.
    mutating func setShuffle(_ mode: ShuffleMode, albums: [Album] = []) {
        let now = current
        // Albums may have left the picked list behind. Then the album that plays now takes its place.
        if !original.contains(now) { original = albums.first { $0.songs.contains(now) }?.songs ?? [now] }
        switch mode {
        case .off: tracks = original
        case .songs:
            var rest = original
            rest.remove(at: rest.firstIndex(of: now)!)
            tracks = [now] + rest.shuffled()
        case .albums:
            // Only what the list has of this album: it may be one artist's part.
            tracks = Album(name: now.album, songs: original.filter { $0.album == now.album }).songs
                // A voice memo isn't in the library, and doesn't lead on into it.
                + (albums.contains { $0.songs.contains(now) } ? albums.filter { $0.name != now.album }.shuffled().flatMap(\.songs) : [])
        }
        index = tracks.firstIndex(of: now)!
    }

    /// False when the queue is finished. Pressing Next leaves a repeated song; reaching its end does not.
    mutating func advance(_ mode: RepeatMode, pressed: Bool) -> Bool {
        if mode == .one && !pressed { return true }
        if index + 1 < tracks.count { index += 1; return true }
        guard mode != .off else { return false }
        index = 0
        return true
    }

    mutating func goBack() { index = max(0, index - 1) }
}

/// Plays the user's own files.
@Observable final class LocalPlayer: PlaybackSource {
    private(set) var nowPlaying: NowPlaying?
    private(set) var volume: Int? = UserDefaults.standard.object(forKey: "volume") as? Int ?? 70
    var shuffle = ShuffleMode(saved: UserDefaults.standard.object(forKey: "shuffle")) {
        didSet { UserDefaults.standard.set(shuffle.rawValue, forKey: "shuffle"); if let song, !song.isBook { queue!.setShuffle(shuffle, albums: albums()); publish() } }
    }
    var repeatMode = RepeatMode(rawValue: UserDefaults.standard.string(forKey: "repeat") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(repeatMode.rawValue, forKey: "repeat") }
    }
    var equalizer = Equalizer(rawValue: UserDefaults.standard.string(forKey: "equalizer") ?? "") ?? .off {
        didSet { UserDefaults.standard.set(equalizer.rawValue, forKey: "equalizer"); sound.equalizer = equalizer }
    }
    /// No song gets louder than this. 100 is no limit.
    var volumeLimit = UserDefaults.standard.object(forKey: "volumeLimit") as? Int ?? 100 {
        didSet { UserDefaults.standard.set(volumeLimit, forKey: "volumeLimit"); setVolume(volume!) }
    }
    /// While the limit is being picked, everything is this loud. Afterwards the volume is back where it was.
    var volumeTrial: Int? { didSet { sound.volume = loudness } }
    private var loudness: Float { Float(volumeTrial ?? min(volume!, volumeLimit)) / 100 }
    var soundCheck = UserDefaults.standard.bool(forKey: "soundCheck") {
        didSet { UserDefaults.standard.set(soundCheck, forKey: "soundCheck"); level() }
    }
    var bookSpeed = BookSpeed(rawValue: UserDefaults.standard.string(forKey: "bookSpeed") ?? "") ?? .normal {
        didSet { UserDefaults.standard.set(bookSpeed.rawValue, forKey: "bookSpeed"); sound.rate = bookSpeed.rate; if queue != nil { publish() } }
    }
    /// Where each book goes on, in seconds, by `Track.key`.
    var bookPlaces = UserDefaults.standard.dictionary(forKey: "bookPlaces") as? [String: Double] ?? [:] {
        didSet { if bookPlaces != oldValue { UserDefaults.standard.set(bookPlaces, forKey: "bookPlaces") } }
    }
    let chapterList = BookChapters()
    /// Stars by `Track.key`.
    var ratings = UserDefaults.standard.dictionary(forKey: "ratings") as? [String: Int] ?? [:] {
        didSet { UserDefaults.standard.set(ratings, forKey: "ratings") }
    }
    var song: Track? { queue?.current }
    /// The whole library, for shuffling albums.
    @ObservationIgnored var albums: () -> [Album] = { [] }
    @ObservationIgnored var onChange: () -> Void = {}
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    @ObservationIgnored let sound = SoundEngine()
    @ObservationIgnored private let check: SoundCheck
    @ObservationIgnored private var measuring: Task<Void, Never>?
    @ObservationIgnored private var queue: PlayQueue?
    @ObservationIgnored private var remoteReady = false
    @ObservationIgnored private var following: Task<Void, Never>?

    init(check: SoundCheck = SoundCheck()) {
        self.check = check
        sound.volume = loudness
        sound.equalizer = equalizer
        sound.rate = bookSpeed.rate
        sound.onEnd = { [weak self] in self?.finished() }
        sound.onOutputChange = { [weak self] in self?.publish() }
    }

    /// A book goes on where it stopped, unless `start` says otherwise.
    func play(_ tracks: [Track], startAt index: Int? = nil, shuffled: ShuffleMode? = nil, from start: Double? = nil) {
        savePlace()
        if let shuffled, shuffled != shuffle { shuffle = shuffled }
        queue = PlayQueue(tracks, startAt: index, shuffle: tracks.first?.isBook == true ? .off : shuffle, albums: albums())
        load(play: true, from: start)
    }

    /// Loads the current song, moving past files that won't open.
    private func load(play: Bool, from start: Double? = nil) {
        guard queue != nil else { return }
        var skipped = 0
        while let track = queue?.current {
            if sound.open(URL(fileURLWithPath: track.path), changesSpeed: track.isBook) {
                level()
                if track.isBook {
                    sound.seek(to: start ?? bookPlaces[track.key] ?? 0)
                    Task { await chapterList.load(track); if song == track { publish() } }
                }
                if play { sound.play() }
                if skipped > 0 { onProblem(skipped == 1 ? "Skipped a file that won't open" : "Skipped \(skipped) files that won't open") }
                connectMediaKeys()
                return publish()
            }
            skipped += 1
            if skipped >= queue!.tracks.count || !advance(pressed: true, isBroken: true) { break }
        }
        // The sound may still have the file from before. Its place isn't this book's.
        queue = nil
        stop()
        onProblem("These files won't open. Is the music folder still there?")
    }

    func stop() {
        savePlace()
        sound.close()
        queue = nil
        publish()
    }

    /// Sets how loud the current song plays, and gets the next one ready.
    private func level() {
        measuring?.cancel()
        guard soundCheck, let queue else { sound.gain = nil; return }
        sound.gain = check.gain(for: queue.current) ?? SoundCheck.gain(SoundCheck.guess)
        measuring = Task { [check, sound] in
            await check.measure(queue.current)
            guard !Task.isCancelled else { return }
            if let gain = check.gain(for: queue.current) { sound.gain = gain }
            await check.measure(queue.upcoming)
        }
    }

    private func publish() {
        if let track = queue?.current {
            nowPlaying = NowPlaying(title: track.title, artist: track.artist, album: track.album, duration: sound.duration,
                                    elapsed: sound.currentTime, asOf: .now, isPlaying: sound.isPlaying,
                                    appID: Bundle.main.bundleIdentifier, artwork: .file(track.path),
                                    sequence: "\(queue!.index + 1) of \(queue!.tracks.count)")
            if track.isBook {
                nowPlaying!.rate = bookSpeed.rate
                nowPlaying!.sequence = ""
                if let chapter { (nowPlaying!.album, nowPlaying!.sequence) = (chapters[chapter].title, "\(chapter + 1) of \(chapters.count)") }
            }
        } else { nowPlaying = nil }
        followBook()
        publishToSystem()
        onChange()
    }

    /// While a book plays, this comes back at the next chapter, and at least every ten seconds to save the place.
    private func followBook() {
        following?.cancel()
        savePlace()
        guard sound.isPlaying, song?.isBook == true else { return }
        let next = chapter.flatMap { $0 + 1 < chapters.count ? (chapters[$0 + 1].start - sound.currentTime) / bookSpeed.rate : nil } ?? 10
        following = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.1, min(10, next))))
            if !Task.isCancelled { self?.publish() }
        }
    }

    // MARK: Controls

    /// False when the queue is finished. Repeat is for songs: a book just ends. And a file that won't open isn't tried again.
    private func advance(pressed: Bool, isBroken: Bool = false) -> Bool {
        let mode = song?.isBook == true || isBroken && repeatMode == .one ? .off : repeatMode
        return queue?.advance(mode, pressed: pressed) == true
    }

    func playPause() {
        guard queue != nil else { return }
        if sound.isPlaying { sound.pause() } else { sound.play() }
        publish()
    }

    func pause() { if sound.isPlaying { playPause() } }

    func next() {
        if skipChapter(1) { return }
        let playing = sound.isPlaying
        guard advance(pressed: true) else { return }
        load(play: playing)
    }

    func previous() {
        if skipChapter(-1) { return }
        if sound.currentTime > 3 || queue?.index == 0 { return seek(to: 0) }
        let playing = sound.isPlaying
        queue?.goBack()
        load(play: playing)
    }

    func seek(to seconds: Double) {
        guard queue != nil else { return }
        sound.seek(to: seconds)
        publish()
    }

    func setVolume(_ value: Int) {
        volume = max(0, min(volumeLimit, value))
        sound.volume = loudness
        UserDefaults.standard.set(volume, forKey: "volume")
    }

    private func finished() {
        if advance(pressed: false) { load(play: true) } else { publish() }
    }

    // MARK: Media keys and Control Center

    private func connectMediaKeys() {
        guard !remoteReady, !sound.isRehearsal else { return }
        remoteReady = true
        let center = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor @Sendable (LocalPlayer) -> Void) {
            command.addTarget { @Sendable [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
        }
        on(center.playCommand) { if !$0.sound.isPlaying { $0.playPause() } }
        on(center.pauseCommand) { $0.pause() }
        on(center.togglePlayPauseCommand) { $0.playPause() }
        on(center.nextTrackCommand) { $0.next() }
        on(center.previousTrackCommand) { $0.previous() }
        center.changePlaybackPositionCommand.addTarget { @Sendable [weak self] event in
            guard let time = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime else { return .commandFailed }
            Task { @MainActor in self?.seek(to: time) }
            return .success
        }
    }

    private func publishToSystem() {
        guard !sound.isRehearsal else { return }
        let center = MPNowPlayingInfoCenter.default()
        guard let now = nowPlaying else { center.nowPlayingInfo = nil; center.playbackState = .stopped; return }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle: now.title, MPMediaItemPropertyArtist: now.artist, MPMediaItemPropertyAlbumTitle: now.album,
            MPMediaItemPropertyPlaybackDuration: now.duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: now.elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: now.isPlaying ? now.rate : 0.0,
        ]
        center.playbackState = now.isPlaying ? .playing : .paused
    }
}
