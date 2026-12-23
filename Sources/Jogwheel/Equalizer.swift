import AVFoundation

/// The iPod's equalizer presets, in its order.
nonisolated enum Equalizer: String, CaseIterable, Sendable {
    case off = "Off", acoustic = "Acoustic", bassBooster = "Bass Booster", bassReducer = "Bass Reducer", classical = "Classical", dance = "Dance", deep = "Deep"
    case electronic = "Electronic", flat = "Flat", hipHop = "Hip-Hop", jazz = "Jazz", latin = "Latin", loudness = "Loudness", lounge = "Lounge", piano = "Piano", pop = "Pop"
    case rnb = "R&B", rock = "Rock", smallSpeakers = "Small Speakers", spokenWord = "Spoken Word", trebleBooster = "Treble Booster", trebleReducer = "Treble Reducer", vocalBooster = "Vocal Booster"

    var title: String { rawValue }

    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    /// Decibels for all frequencies, then for each band. Fitted to Apple's iPod equalizer (AUiPodEQ, which iOS still has), whose curves
    /// were measured at 19 frequencies. They match it to within 1 dB. Like the original, a preset lowers what it doesn't boost, so nothing distorts.
    var curve: (all: Float, bands: [Float]) {
        switch self {
        case .off, .flat: (0, [0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        case .acoustic: (-2.1, [1.7, 1.8, 0.8, -2.4, 0.3, -1.4, 0, 1.1, 1.7, -1.8])
        case .bassBooster: (-3.1, [1.8, 2.1, 0.9, 2.8, -1.7, -2.6, -1.8, -1.8, -1.1, -2.7])
        case .bassReducer: (-2.3, [-4.3, -2.1, -1.4, -3.2, 1.3, 2.2, 1.4, 1.4, 0.8, 2.1])
        case .classical: (-3.9, [3, 1.7, 0.9, -0.5, -2.5, -1.7, -0.9, 0.3, 0.9, 2.2])
        case .dance: (-2.4, [-3.2, 1.8, 1.9, -2.5, -2.4, -0.9, 1.2, 0.8, 0.9, -3.9])
        case .deep: (-3.5, [2.9, 1.9, -0.1, -0.9, -0.7, 1.2, 1.2, -1.9, -2.2, -5.6])
        case .electronic: (-2.6, [2.1, 1.3, -0.7, -1.1, -4.5, -1, -1.7, -1.3, 0.2, 2.5])
        case .hipHop: (-4, [3.3, 2.5, 2.2, 0.2, -2.2, -2.5, -0.8, -0.8, -1.3, 2.7])
        case .jazz: (-3.4, [-0.5, -0.3, 0, 0.6, 0, -1.4, -0.8, 0.3, 0.5, 3.1])
        case .latin: (-3.5, [3, 1.6, -0.5, -0.8, -1.3, -2.2, -1.9, -0.9, 0.7, 3.4])
        case .loudness: (-5, [4.4, 2.5, -0.9, -0.8, -0.7, -0.6, -1, -6.7, 5.3, -1])
        case .lounge: (-2.8, [-1, -0.7, -0.7, -0.2, 2.6, 1.3, -0.8, -4.2, 1.4, 0.6])
        case .piano: (-1.8, [0.7, -0.5, -1.8, 0, 1, -0.3, 2.2, -0.3, -0.9, -2.3])
        case .pop: (-3.2, [-3.9, -2.4, -1, 0.2, 2.5, 2.4, 0.2, -0.6, -0.7, -4.6])
        case .rnb: (-4.6, [-1.6, 3.4, 3.4, -1.3, -4.2, -3.1, -0.6, 0.4, 0.3, 0.7])
        case .rock: (-3.4, [2.8, 2.1, 0.7, -0.9, -1.5, -2.9, -1, 0.3, 1.1, 2.8])
        case .smallSpeakers: (-3.2, [2.6, 1.8, 1.4, 1, 0.5, -0.3, -1.2, -1.9, -1.5, -6.3])
        case .spokenWord: (-2.5, [-4.7, -2.4, -1.3, -0.6, 0.8, 1.7, 1.8, 1.6, 0.9, -2])
        case .trebleBooster: (-3.7, [-1.8, -1.4, -1.4, -1.5, -1.4, -1.4, -0.3, 1.5, 1.4, 3.5])
        case .trebleReducer: (-1.8, [1.5, 1.1, 1.2, 1.2, 1.2, 1.1, -0.8, -2.9, -1.9, -4.9])
        case .vocalBooster: (-4, [-1.4, -3.3, -3.3, -0.6, 1.7, 3.5, 1.8, 0.2, -0.1, -3.5])
        }
    }
}

extension AVAudioUnitEQ {
    func use(_ preset: Equalizer) {
        let curve = preset.curve
        globalGain = curve.all
        for (i, band) in bands.enumerated() {
            band.filterType = .parametric
            band.frequency = Equalizer.frequencies[i]
            band.bandwidth = 1.2
            band.gain = curve.bands[i]
            band.bypass = false
        }
        bypass = preset == .off
    }
}

// MARK: Settings > EQ

extension PlayerModel {
    var equalizerRow: Row {
        Row(title: "EQ", detail: files.equalizer.title, opens: true) { [self] in
            open(.equalizer)
            move(to: Equalizer.allCases.firstIndex(of: files.equalizer)!)
        }
    }
    var equalizerRows: [Row] {
        Equalizer.allCases.map { e in Row(title: e.title, detail: e == files.equalizer ? "✓" : "") { [self] in files.equalizer = e } }
    }
}
