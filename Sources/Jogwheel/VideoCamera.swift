import AVFoundation
import Observation
import SwiftUI

/// What films. Tests bring one that needs no camera.
protocol Filming: AnyObject {
    /// What the camera sees.
    var picture: CALayer { get }
    var currentTime: TimeInterval { get }
    /// Called whenever a recording has ended, whether or not that was wanted, and says whether there is something to keep. Without a recording it means that the camera doesn't work.
    var onEnd: (Bool) -> Void { get set }
    func open()
    /// Ends the recording first.
    func close()
    func record(to file: URL)
    func stop()
}

/// Video Camera on the Tall (p. 52 to 55): films named after the date and time. The original's effects are left out.
@Observable final class VideoCamera {
    struct Clip: Hashable { var file: URL, date: Date, length: Double }
    enum State { case idle, recording, saving }

    private(set) var clips: [Clip] = []
    private(set) var state = State.idle
    /// Whether macOS lets Jogwheel use the camera. Nil until the user has answered.
    private(set) var isAllowed: Bool?
    /// The camera is only on while the viewfinder is on the screen.
    private(set) var isOpen = false

    @ObservationIgnored var folder = URL.applicationSupportDirectory.appending(path: "Jogwheel/Camera Roll")
    @ObservationIgnored var onProblem: (String) -> Void = { _ in }
    @ObservationIgnored var ask: () async -> (camera: Bool, microphone: Bool) = {
        // Without this text in its Info.plist, macOS would end the app for asking. Only the built app has it.
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil, await AVCaptureDevice.requestAccess(for: .video) else { return (false, false) }
        return (true, await AVCaptureDevice.requestAccess(for: .audio))
    }
    @ObservationIgnored var hasCamera: () -> Bool = { AVCaptureDevice.default(for: .video) != nil }
    @ObservationIgnored var trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    @ObservationIgnored lazy var film: any Filming = MacCamera()
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var reading: Task<Void, Never>?

    var elapsed: Double { state == .recording ? film.currentTime : 0 }

    /// Says whether the viewfinder can open.
    func load() async -> Bool {
        read()
        let answer = await ask()
        isAllowed = answer.camera
        if answer.camera, !answer.microphone { onProblem("Your videos will have no sound. Jogwheel may not use the microphone.") }
        return answer.camera && hasCamera()
    }

    func read() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        let known = Dictionary(clips.map { ($0.file, $0.length) }) { $1 }
        clips = files.filter { $0.pathExtension == "mov" && $0.lastPathComponent != file?.lastPathComponent }.map { file in
            Clip(file: file, date: (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast, length: known[file] ?? 0)
        }.sorted { $0.date > $1.date }
        reading?.cancel()
        reading = Task {
            for clip in clips where clip.length == 0 {
                let length = try? await AVURLAsset(url: clip.file).load(.duration).seconds
                if Task.isCancelled { return }
                if let length, length.isFinite, let i = clips.firstIndex(where: { $0.file == clip.file }) { clips[i].length = length }
            }
        }
    }

    func open() {
        isOpen = true
        film.onEnd = { [weak self] in self?.ended($0) }
        film.open()
    }
    func close() {
        isOpen = false
        save()
        film.close()
    }

    func startOrStop() { if state == .idle { start() } else { save() } }
    private func start() {
        let file = folder.appending(path: VoiceMemos.newName() + ".mov")
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return onProblem("The recording couldn't start.") }
        (self.file, state) = (file, .recording)
        film.record(to: file)
    }
    /// The end of the film still has to be written, so it is in the Camera Roll a moment later.
    func save() {
        guard state == .recording else { return }
        state = .saving
        film.stop()
    }
    private func ended(_ isSaved: Bool) {
        let before = state
        (file, state) = (nil, .idle)
        read()
        if before == .idle { close(); onProblem("The camera couldn't start. Another app may be using it.") }
        else if !isSaved { onProblem("The recording failed. Is a camera connected?") }
        else if before == .recording { onProblem("The recording ended. What was recorded is saved.") }
    }

    func delete(_ clips: [Clip]) {
        do { for clip in clips { try trash(clip.file) } } catch { onProblem(clips.count == 1 ? "This video couldn't be deleted." : "Not every video could be deleted.") }
        read()
    }
}

/// The Mac's camera. The microphone, if it is allowed, only listens during a recording.
private final class MacCamera: NSObject, Filming, AVCaptureFileOutputRecordingDelegate {
    var onEnd: (Bool) -> Void = { _ in }
    let picture: CALayer
    private let rig = Rig(), queue = DispatchQueue(label: "Jogwheel camera")
    private var isFilming = false, closesAfterwards = false

    override init() {
        let layer = AVCaptureVideoPreviewLayer(session: rig.session)
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = .black
        picture = layer
    }

    var currentTime: TimeInterval { let time = rig.output.recordedDuration.seconds; return time.isFinite ? time : 0 }

    func open() {
        closesAfterwards = false
        queue.async { [rig] in if !rig.open() { Task { @MainActor in self.onEnd(false) } } }
    }
    func close() {
        closesAfterwards = isFilming
        if !isFilming { queue.async { [rig] in rig.close() } }
    }
    func record(to file: URL) {
        isFilming = true
        queue.async { [rig] in if !rig.record(to: file, telling: self) { Task { @MainActor in self.ended(false) } } }
    }
    func stop() { queue.async { [rig] in rig.output.stopRecording() } }

    private func ended(_ isSaved: Bool) {
        isFilming = false
        queue.async { [rig, closesAfterwards] in if closesAfterwards { rig.close() } else { rig.muteAgain() } }
        onEnd(isSaved)
    }
    nonisolated func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo file: URL, from connections: [AVCaptureConnection], error: (any Error)?) {
        // A full 2 GB or an unplugged camera is an error too, but what was filmed until then is fine.
        let isSaved = error == nil || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        Task { @MainActor in self.ended(isSaved) }
    }

    /// Everything that can take a moment, so only the queue changes it.
    private nonisolated struct Rig: @unchecked Sendable {
        let session = AVCaptureSession(), output = AVCaptureMovieFileOutput()

        func open() -> Bool {
            if session.isRunning { return true }
            close()
            guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera) else { return false }
            session.beginConfiguration()
            if session.canAddInput(input) { session.addInput(input) }
            if session.canAddOutput(output) { session.addOutput(output) }
            // The original films 640 x 480. Cameras in Macs are wider.
            session.sessionPreset = session.canSetSessionPreset(.hd1280x720) ? .hd1280x720 : .high
            output.maxRecordedFileSize = 2_000_000_000
            session.commitConfiguration()
            session.startRunning()
            return session.isRunning
        }
        func close() {
            session.stopRunning()
            // The next time it may be another camera.
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
        }
        func record(to file: URL, telling delegate: any AVCaptureFileOutputRecordingDelegate) -> Bool {
            // Without a picture, starting would end the app.
            guard session.isRunning, let connection = output.connection(with: .video), connection.isActive, connection.isEnabled else { return false }
            if AVCaptureDevice.authorizationStatus(for: .audio) == .authorized, let microphone = AVCaptureDevice.default(for: .audio), let input = try? AVCaptureDeviceInput(device: microphone), session.canAddInput(input) {
                session.addInput(input)
            }
            output.startRecording(to: file, recordingDelegate: delegate)
            return true
        }
        func muteAgain() { session.inputs.filter { $0.ports.contains { $0.mediaType == .audio } }.forEach(session.removeInput) }
    }
}

/// The viewfinder, with the recording time in the upper right corner.
struct CameraView: View {
    let model: PlayerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let camera = model.media.camera, isRecording = camera.state == .recording
        Picture(layer: camera.film.picture).background(.black)
            .accessibilityElement().accessibilityLabel(isRecording ? "Recording" : "Viewfinder")
            .overlay(alignment: .topTrailing) {
                TimelineView(.periodic(from: .now, by: 0.5)) { now in
                    HStack(spacing: 5) {
                        if isRecording { Circle().fill(ScreenColor.recording).frame(width: 9, height: 9).opacity(reduceMotion || Int(now.date.timeIntervalSinceReferenceDate * 2) % 2 == 0 ? 1 : 0) }
                        model.label(clock(camera.elapsed)).monospacedDigit().foregroundStyle(.white)
                    }
                    .padding(.horizontal, 7).frame(height: 19)
                    .background(.black.opacity(0.5), in: .capsule)
                }
                .padding(6)
            }
    }

    private struct Picture: NSViewRepresentable {
        let layer: CALayer

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            view.layer = layer
            view.wantsLayer = true
            return view
        }
        func updateNSView(_ view: NSView, context: Context) {}
    }
}

extension PlayerModel {
    /// The viewfinder lies on top of the Camera Roll, so Menu leads there, as on the original.
    func openCamera() {
        let camera = media.camera
        camera.onProblem = { [weak self] problem in
            guard let self else { return }
            if !camera.isOpen { stopFilming() }
            show(problem)
        }
        open(.media(.cameraRoll))
        let opened = path.stack
        Task {
            // Macs ask only once. Whoever has gone on meanwhile isn't called back.
            if await camera.load(), path.stack == opened, popup == nil { open(.media(.camera)) }
        }
    }

    /// Nothing should film from behind a black screen, or while the player is hidden.
    func stopFilming() { if path.screen == .media(.camera) { back(to: .media(.cameraRoll)) } }

    var clipRows: [Row] {
        let camera = media.camera, films = camera.clips.map { FoundFile(path: $0.file.path, folders: []) }
        return camera.clips.enumerated().map { i, clip in
            var row = Row(title: recorded(clip.date), detail: clock(clip.length)) { [self] in play(films[i], among: films) }
            row.more = { [self] in
                [Row(title: "Delete") { [self] in camera.delete([clip]); move(to: path.selected) },
                 Row(title: "Delete All") { [self] in ask("Move all \(camera.clips.count) videos to the Trash?", "Delete All") { [self] in camera.delete(camera.clips); move(to: 0) } },
                 Row(title: "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([clip.file]) }]
            }
            return row
        }
    }

    var clipNote: String {
        let camera = media.camera
        return switch camera.isAllowed {
        case false?: "To record, open System Settings, Privacy & Security, Camera, and switch on Jogwheel."
        case true? where !camera.hasCamera(): "Connect a camera to record."
        case nil where camera.clips.isEmpty: "macOS asks whether Jogwheel may use the camera and the microphone. It keeps nothing until you record."
        default: camera.clips.isEmpty ? "Your recordings will be here." : "Keep the centre button pressed to delete a video."
        }
    }
}
