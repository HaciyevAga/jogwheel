import Accelerate
import AVFoundation

/// Settings > Sound Check. iTunes writes a song's loudness into its tags, but most files have no such tag and different programs
/// measure differently. So Jogwheel ignores the tags and measures every song itself, once, when it plays or is up next.
final class SoundCheck {
    /// Songs end up this loud, in LUFS, like in Apple Music. Most pop is louder than that, so it gets quieter rather than distorted.
    static let target = -16.0
    /// Until a song is measured, it plays as if it were an ordinary loud one. That takes a fraction of a second.
    static let guess = -9.0

    private struct Measured: Codable { var modified: Double, loudness: Double }
    private let cache: URL
    private lazy var known = (try? JSONDecoder().decode([String: Measured].self, from: Data(contentsOf: cache))) ?? [:]

    init(cache: URL = .applicationSupportDirectory.appending(path: "Jogwheel/loudness.json")) { self.cache = cache }

    /// How much louder or quieter to play this song, in decibels. Nil if it hasn't been measured.
    func gain(for song: Track) -> Double? {
        known[song.path].flatMap { $0.modified == song.modified ? Self.gain($0.loudness) : nil }
    }
    /// More than 20 decibels would mostly bring out the hiss.
    static func gain(_ loudness: Double) -> Double { min(20, target - loudness) }

    func measure(_ song: Track) async {
        guard gain(for: song) == nil else { return }
        let loudness = await Loudness.of(URL(filePath: song.path))
        guard !Task.isCancelled else { return }
        // Silence, and files that can't be read, stay as they are.
        known[song.path] = Measured(modified: song.modified, loudness: loudness ?? Self.target)
        try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(known).write(to: cache, options: .atomic)
    }
}

/// How loud a file sounds to people, in LUFS: ITU-R BS.1770, which broadcasters and streaming services use too.
nonisolated enum Loudness {
    /// Nil for silence. Only the first 20 minutes of a long file count.
    @concurrent static func of(_ url: URL) async -> Double? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat, step = AVAudioFrameCount(format.sampleRate / 10), channels = Int(format.channelCount)
        guard step > 0, let part = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: step) else { return nil }
        var ears = (0..<channels).compactMap { _ in vDSP.Biquad(coefficients: hearing(at: format.sampleRate), channelCount: 1, sectionCount: 2, ofType: Float.self) }
        guard ears.count == channels else { return nil }

        /// The power in each tenth of a second.
        var steps: [Double] = []
        while steps.count < 12_000, !Task.isCancelled, (try? file.read(into: part, frameCount: step)) != nil, part.frameLength > 0 {
            guard part.frameLength == step else { continue }
            var power = 0.0
            for c in 0..<channels {
                power += Double(vDSP.meanSquare(ears[c].apply(input: UnsafeBufferPointer(start: part.floatChannelData![c], count: Int(step)))))
            }
            steps.append(channels == 1 ? power * 2 : power)  // mono comes out of both speakers
        }
        return loudness(of: steps)
    }

    /// The average, but without the silent and the much quieter parts.
    static func loudness(of steps: [Double]) -> Double? {
        // Blocks of 0.4 seconds, each starting 0.1 after the last. A shorter song is one block.
        let blocks = steps.count < 4 ? (steps.isEmpty ? [] : [mean(steps[...])]) : (0...steps.count - 4).map { mean(steps[$0..<$0 + 4]) }
        let heard = blocks.filter { level($0) > -70 }
        guard !heard.isEmpty else { return nil }
        let floor = level(mean(heard[...])) - 10
        return level(mean(heard.filter { level($0) > floor }[...]))
    }
    private static func mean(_ values: ArraySlice<Double>) -> Double { values.reduce(0, +) / Double(values.count) }
    private static func level(_ power: Double) -> Double { power > 0 ? 10 * log10(power) - 0.691 : -.infinity }

    /// The standard's two filters: a head makes high notes louder, and ears barely hear very low ones.
    private static func hearing(at rate: Double) -> [Double] {
        func filter(_ hertz: Double, _ q: Double, _ top: (Double, Double) -> [Double]) -> [Double] {
            let k = tan(.pi * hertz / rate), a = 1 + k / q + k * k
            return top(k, q).map { $0 / a } + [2 * (k * k - 1) / a, (1 - k / q + k * k) / a]
        }
        let high = pow(10, 3.999843853973347 / 20), band = pow(high, 0.4996667741545416)
        return filter(1681.974450955533, 0.7071752369554196) { k, q in [high + band * k / q + k * k, 2 * (k * k - high), high - band * k / q + k * k] }
            // The standard doesn't scale this one's top, which is 1, -2, 1.
            + filter(38.13547087602444, 0.5003270373238773) { k, q in [1, -2, 1].map { $0 * (1 + k / q + k * k) } }
    }
}
