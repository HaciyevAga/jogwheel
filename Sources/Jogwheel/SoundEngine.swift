import AVFoundation

/// Plays one file at a time. AVAudioPlayer would be simpler, but it has no equalizer.
final class SoundEngine {
    /// Made when something plays for the first time, because that wakes the Mac's sound system.
    lazy var engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private lazy var filter = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
    /// Only in the way of audiobooks. Songs don't need it, and it takes no more than two channels.
    private let stretch = AVAudioUnitTimePitch()
    private var stretches = false
    /// What the nodes are connected for.
    private var route: (format: AVAudioFormat, stretches: Bool)?
    /// Keeps songs that Sound Check makes louder from distorting.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var file: AVAudioFile?
    /// Where in the file `node` started, or where it was paused.
    private var place = 0.0
    /// The last known position. macOS forgets it when the sound output changes.
    private var seen = (place: 0.0, at: 0.0)
    /// The last moment that was played before this start. Until there is a newer one, macOS answers with the time of the song before.
    private var stale: AVAudioFramePosition?
    /// Counts starts, so that the end of an earlier one is ignored.
    private var start = 0
    private var watching = false
    /// Tests play into memory. Then it needs no sound output, and stays out of Control Center.
    var isRehearsal = false

    private(set) var isPlaying = false
    /// The file has played to its end.
    var onEnd: () -> Void = {}
    /// The sound output changed, and playing went on or had to stop.
    var onOutputChange: () -> Void = {}
    var equalizer = Equalizer.off { didSet { if watching { filter.use(equalizer) } } }
    /// How fast it plays, without changing the voice. Only for files opened with `changesSpeed`.
    var rate = 1.0 { didSet { stretch.rate = Float(rate) } }
    /// Decibels for the current file. Nil leaves it as it is.
    var gain: Double? { didSet { if watching { level() } } }
    var volume: Float = 1 { didSet { if watching { engine.mainMixerNode.outputVolume = volume } } }

    var duration: Double { file.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0 }

    var currentTime: Double {
        guard isPlaying else { return place }
        let now = ProcessInfo.processInfo.systemUptime
        // Asking about a time that isn't valid yet would crash.
        if let rendered = node.lastRenderTime, rendered.isSampleTimeValid, rendered.sampleTime != stale, let time = node.playerTime(forNodeTime: rendered) {
            seen = (place + max(0, Double(time.sampleTime) / time.sampleRate), now)
            return min(duration, seen.place)
        }
        return min(duration, seen.place + (now - seen.at) * (stretches ? rate : 1))
    }

    /// Loads a file, ready at its start. If it won't open, whatever was loaded stays.
    func open(_ url: URL, changesSpeed: Bool = false) -> Bool {
        guard let new = try? AVAudioFile(forReading: url), new.length > 0 else { return false }
        halt()
        file = new
        place = 0
        stretches = changesSpeed && new.processingFormat.channelCount <= 2
        return true
    }

    func play() {
        guard file != nil, !isPlaying, wake() else { return }
        begin()
    }

    func pause() {
        halt()
        if watching { engine.pause() }
    }

    func close() {
        pause()
        file = nil
        place = 0
    }

    func seek(to seconds: Double) {
        let wasPlaying = isPlaying
        halt()
        // Stays short of the end, which would start the next song.
        place = max(0, min(seconds, duration - 0.5))
        if wasPlaying { play() }
    }

    private func halt() {
        place = currentTime
        guard isPlaying else { return }
        isPlaying = false
        start += 1
        node.stop()
        // Otherwise it ends the old place first, and at a slower speed it then stays silent for seconds.
        if stretches { stretch.reset() }
    }

    /// Gets the engine running for the current file. False on a Mac without any sound output.
    private func wake() -> Bool {
        guard let file, isRehearsal || Headphones.output != nil else { return false }
        if !watching {
            watching = true
            engine.attach(node)
            engine.attach(filter)
            filter.use(equalizer)
            engine.attach(limiter)
            engine.attach(stretch)
            engine.mainMixerNode.outputVolume = volume
            NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.outputChanged() }
            }
        }
        if route?.format != file.processingFormat || route?.stretches != stretches {
            route = (file.processingFormat, stretches)
            // Without both, a song starts late or stays silent after one with a lower sample rate.
            engine.stop()
            engine.reset()
            engine.disconnectNodeInput(engine.mainMixerNode)
            if stretches {
                engine.connect(node, to: stretch, format: file.processingFormat)
                engine.connect(stretch, to: engine.mainMixerNode, fromBus: 0, toBus: 0, format: file.processingFormat)
            } else {
                engine.connect(node, to: engine.mainMixerNode, fromBus: 0, toBus: 0, format: file.processingFormat)
            }
        }
        if !engine.isRunning {
            // The output may have changed since. A headset on a call has only one channel.
            let output = engine.outputNode.outputFormat(forBus: 0)
            guard output.sampleRate > 0, output.channelCount > 0 else { return false }
            // The mixer comes first, so that everything after it works at one sample rate, whatever the file has.
            let format = AVAudioFormat(standardFormatWithSampleRate: output.sampleRate, channels: min(2, output.channelCount))
            engine.connect(engine.mainMixerNode, to: filter, format: format)
            engine.connect(filter, to: limiter, format: format)
            engine.connect(limiter, to: engine.outputNode, format: format)
            try? engine.start()
        }
        return engine.isRunning
    }

    private func level() {
        // The mixer turns mono down by 3 dB when it sends it to both speakers. This undoes it, so mono is as loud as the same song in stereo.
        let mono = file?.processingFormat.channelCount == 1 ? 2.0.squareRoot() : 1
        // The node's volume may go above 1, and it glides, so nothing clicks if this comes in the middle of a song.
        node.volume = Float(mono * pow(10, (gain ?? 0) / 20))
        limiter.bypass = gain == nil
    }

    /// Plays from `place` to the end of the file.
    private func begin() {
        guard let file else { return }
        let first = min(file.length - 1, AVAudioFramePosition(place * file.processingFormat.sampleRate))
        // A day of sound is more than macOS takes at once.
        let count = AVAudioFrameCount(clamping: file.length - first), next = first + AVAudioFramePosition(count)
        start += 1
        let start = start
        node.scheduleSegment(file, startingFrame: first, frameCount: count, at: nil,
                             completionCallbackType: isRehearsal ? .dataRendered : .dataPlayedBack) { @Sendable [weak self] _ in
            Task { @MainActor in self?.ended(start, at: next) }
        }
        seen = (place, ProcessInfo.processInfo.systemUptime)
        level()
        stale = node.lastRenderTime.flatMap { $0.isSampleTimeValid ? $0.sampleTime : nil }
        node.play()
        isPlaying = true
    }

    private func ended(_ start: Int, at frame: AVAudioFramePosition) {
        guard start == self.start, let file else { return }
        halt()
        guard frame >= file.length else {
            place = Double(frame) / file.processingFormat.sampleRate
            return begin()
        }
        place = 0
        onEnd()
        // The next song starts sooner if the engine never stopped.
        if !isPlaying { engine.pause() }
    }

    /// macOS stops the engine when the sound goes somewhere else, or the output's sample rate changes.
    private func outputChanged() {
        guard isPlaying, !engine.isRunning else { return }
        halt()
        play()
        onOutputChange()
    }
}
