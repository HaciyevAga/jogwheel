import AVFoundation
import Observation
import SwiftUI

/// What records. Tests bring one that needs no microphone.
protocol Recorder: AnyObject {
    var currentTime: TimeInterval { get }
    /// How loud it is right now, from 0 to 1.
    var level: Double { get }
    @discardableResult func record() -> Bool
    func pause()
    func stop()
}

extension AVAudioRecorder: Recorder {
    var level: Double { updateMeters(); return max(0, min(1, 1 + Double(averagePower(forChannel: 0)) / 50)) }
}

/// Extras > Voice Memos (p. 46): WAV files, named after the date and time.
@MainActor @Observable final class VoiceMemos: NSObject, AVAudioRecorderDelegate {
    struct Memo: Hashable { var file: URL, date: Date, length: Double }
    enum State { case idle, recording, paused }

    private(set) var memos: [Memo] = []
    private(set) var state = State.idle
    /// Whether macOS lets Jogwheel use the microphone. Nil until the user has answered.
    private(set) var isAllowed: Bool?
    var isHighQuality = UserDefaults.standard.object(forKey: "memoQualityHigh") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isHighQuality, forKey: "memoQualityHigh") }
    }

    /// After two hours a recording goes on in a new memo.
    static let limit = 7200.0

    @ObservationIgnored var folder = URL.applicationSupportDirectory.appending(path: "Jogwheel/Voice Memos")
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    @ObservationIgnored var ask: () async -> Bool = {
        // Without this text in its Info.plist, macOS would end the app for asking. Only the built app has it.
        Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") == nil ? false : await AVCaptureDevice.requestAccess(for: .audio)
    }
    @ObservationIgnored var hasMicrophone: () -> Bool = { AVCaptureDevice.default(for: .audio) != nil }
    @ObservationIgnored var makeRecorder: (URL, [String: Any]) throws -> any Recorder = { file, settings in
        let recorder = try AVAudioRecorder(url: file, settings: settings)
        recorder.isMeteringEnabled = true
        return recorder
    }
    @ObservationIgnored var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    @ObservationIgnored private var recorder: (any Recorder)?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var watch: Task<Void, Never>?

    var elapsed: Double { recorder?.currentTime ?? 0 }
    var level: Double { state == .recording ? recorder?.level ?? 0 : 0 }

    func load() async {
        read()
        isAllowed = await ask()
    }

    /// The date and time. Also for videos.
    static func newName() -> String {
        let name = DateFormatter()
        name.locale = Locale(identifier: "en_US_POSIX")
        name.dateFormat = "yyyy-MM-dd HH.mm.ss"
        return name.string(from: .now)
    }

    private func read() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        memos = files.filter { $0.pathExtension == "wav" && $0.lastPathComponent != file?.lastPathComponent }.map { file in
            Memo(file: file, date: (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast, length: AudioTags.track(at: file, modified: 0)?.duration ?? 0)
        }.sorted { $0.date > $1.date }
    }

    func start() {
        guard state == .idle else { return }
        let file = folder.appending(path: Self.newName() + ".wav")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let recorder = try makeRecorder(file, [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: isHighQuality ? 44_100 : 22_050, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
            (recorder as? AVAudioRecorder)?.delegate = self
            guard recorder.record() else { throw CocoaError(.fileWriteUnknown) }
            (self.recorder, self.file, state) = (recorder, file, .recording)
        } catch {
            try? FileManager.default.removeItem(at: file)
            return onProblem("The recording couldn't start. Is a microphone connected?")
        }
        watch = Task { [weak self] in
            while !Task.isCancelled { try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { self?.goOnInANewMemo() } }
        }
    }
    func goOnInANewMemo() {
        guard state == .recording, elapsed >= Self.limit else { return }
        save()
        start()
    }
    func pauseOrResume() {
        switch state {
        case .idle: break
        case .recording: recorder?.pause(); state = .paused
        case .paused: if recorder?.record() == true { state = .recording } else { save(); onProblem("The recording ended. What was recorded is saved.") }
        }
    }
    func save() {
        guard state != .idle else { return }
        let recorder = recorder
        (self.recorder, file, state) = (nil, nil, .idle)  // first, so that the call below doesn't look like a failure
        watch?.cancel()
        recorder?.stop()
        read()
    }
    func delete(_ memo: Memo) {
        do { try trash(memo.file) } catch { onProblem("This memo couldn't be deleted.") }
        read()
    }

    /// Also called when the recording stops by itself, as when the microphone is unplugged.
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let stopped = ObjectIdentifier(recorder)
        Task { @MainActor in
            guard let now = self.recorder, ObjectIdentifier(now) == stopped else { return }
            self.save()
            self.onProblem("The recording ended. What was recorded is saved.")
        }
    }
}

/// The time and how loud it is, above the choices.
struct RecordingView: View {
    let model: PlayerModel

    var body: some View {
        let memos = model.extras.memos
        VStack(spacing: 0) {
            TimelineView(.animation(minimumInterval: 0.1, paused: memos.state != .recording)) { _ in
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: memos.state == .paused ? "pause.fill" : "circle.fill").font(.system(size: 14)).foregroundStyle(memos.state == .paused ? ScreenColor.quietText : ScreenColor.recording)
                        Text(clock(memos.elapsed)).font(.custom("Helvetica Neue", fixedSize: 32).weight(.bold)).monospacedDigit()
                    }
                    GeometryReader { space in
                        ZStack(alignment: .leading) {
                            glass(ScreenColor.bar).border(ScreenColor.barLine, width: 0.5)
                            glass(model.player.screen.barFill).frame(width: space.size.width * memos.level)
                        }
                    }
                    .frame(height: 9).padding(.horizontal, 30)
                    .accessibilityHidden(true)
                }
            }
            .frame(height: 88)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(memos.state == .paused ? "Paused" : "Recording")
            MenuView(model: model)
        }
    }
}

extension PlayerModel {
    func openVoiceMemos() {
        extras.memos.onProblem = { [weak self] problem in
            guard let self else { return }
            if extras.memos.state == .idle, path.screen == .extra(.recording) { back(to: .extra(.voiceMemos)) }
            show(problem)
        }
        open(.extra(.voiceMemos))
        Task { await extras.memos.load() }
    }

    func recordingTakes(_ button: WheelButton) -> Bool {
        guard button == .playPause else { return false }
        extras.memos.pauseOrResume()
        return true
    }

    func memoRows(for extra: Extra) -> [Row] {
        let memos = extras.memos
        /// Played like any song, so Now Playing works for it too.
        func song(_ memo: VoiceMemos.Memo) -> Playable { .files([Track(path: memo.file.path, modified: 0, title: recorded(memo.date), artist: "", album: "Voice Memos", number: 0, duration: memo.length)]) }
        switch extra {
        case .voiceMemos:
            let record = Row(title: memos.state == .idle ? "Start Recording" : memos.state == .paused ? "Paused" : "Recording", detail: memos.state == .idle ? "" : "Open", opens: true) { [self] in
                if memos.state == .idle { pausePlaying(); memos.start() }
                if memos.state != .idle { open(.extra(.recording)) }
            }
            return (memos.isAllowed == true && memos.hasMicrophone() || memos.state != .idle ? [record, Row(title: "Quality", detail: memos.isHighQuality ? "High" : "Low") { memos.isHighQuality.toggle() }] : [])
                + memos.memos.map { memo in Row(title: recorded(memo.date), detail: clock(memo.length), opens: true, plays: song(memo)) { [self] in open(.extra(.memo(memo.file))) } }
        case .recording:
            return [Row(title: memos.state == .paused ? "Resume" : "Pause") { memos.pauseOrResume() }, Row(title: "Stop and Save") { [self] in memos.save(); back(to: .extra(.voiceMemos)) }]
        case .memo(let file):
            guard let memo = memos.memos.first(where: { $0.file == file }) else { return [] }
            return [Row(title: "Play", plays: song(memo)) { [self] in play(song(memo)) },
                    Row(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) },
                    Row(title: "Delete") { [self] in back(to: .extra(.voiceMemos)); memos.delete(memo); move(to: path.selected) }]
        default: return []
        }
    }

    /// "Dec 24, 5:30 PM", for what has no other name.
    func recorded(_ date: Date) -> String { "\(date.formatted(Date.FormatStyle(locale: Clocks.locale).month(.abbreviated).day())), \(extras.clocks.time(date))" }

    func memoNote() -> String? {
        let memos = extras.memos
        return switch memos.isAllowed {
        case nil: "macOS asks whether Jogwheel may use the microphone. It only listens while you record."
        case false?: "To record, open System Settings, Privacy & Security, Microphone, and switch on Jogwheel."
        case true?: memos.hasMicrophone() ? nil : "Connect a microphone to record."
        }
    }
}
