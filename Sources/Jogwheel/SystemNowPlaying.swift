import Foundation
import Observation

/// One line from nowplaying.js. Other apps choose these values, so treat them as untrusted.
nonisolated struct SystemReport: Decodable, Sendable {
    var app: String?
    var playing: Bool?
    var title: String?
    var artist: String?
    var album: String?
    var duration: Double?
    var elapsed: Double?
    var age: Double?
    var error: Bool?

    static func decode(_ line: Data) -> SystemReport? { try? JSONDecoder().decode(SystemReport.self, from: line) }

    func nowPlaying(at now: Date) -> NowPlaying? {
        guard let app, let title = Self.clean(title), !title.isEmpty else { return nil }
        func seconds(_ v: Double?) -> Double { v.map { $0.isFinite ? min(max($0, 0), 359_999) : 0 } ?? 0 }
        return NowPlaying(title: title, artist: Self.clean(artist) ?? "", album: Self.clean(album) ?? "",
                          duration: seconds(duration), elapsed: seconds(elapsed),
                          asOf: now.addingTimeInterval(-seconds(age)), isPlaying: playing ?? false, appID: app)
    }

    private static func clean(_ text: String?) -> String? {
        text.map { String($0.prefix(300)).components(separatedBy: .controlCharacters).joined(separator: " ") }
    }
}

/// Splits a byte stream into lines. Returns nil if a line grows past the limit.
nonisolated struct LineBuffer: Sendable {
    static let limit = 64 * 1024
    private var pending = Data()

    mutating func append(_ data: Data) -> [Data]? {
        pending.append(data)
        var lines: [Data] = []
        while let end = pending.firstIndex(of: 0x0A) {
            lines.append(Data(pending[pending.startIndex..<end]))
            pending = Data(pending[pending.index(after: end)...])
        }
        return pending.count > Self.limit || lines.contains { $0.count > Self.limit } ? nil : lines
    }
}

/// Between songs and ads, macOS briefly reports some other, paused app. Ignore that for a moment.
nonisolated func shouldHold(shown: NowPlaying?, incoming: NowPlaying?, shownFor silence: TimeInterval) -> Bool {
    guard let shown, shown.isPlaying, silence < 1.5 else { return false }
    guard let incoming else { return true }
    return incoming.appID != shown.appID && !incoming.isPlaying
}

/// Reads and controls whichever app macOS considers "now playing".
@Observable final class SystemNowPlaying: PlaybackSource {
    private(set) var nowPlaying: NowPlaying?
    private(set) var isAvailable = true
    var volume: Int? { nil }
    @ObservationIgnored var onChange: () -> Void = {}

    @ObservationIgnored private var helper: Process?
    @ObservationIgnored private var buffer = LineBuffer()
    @ObservationIgnored private var lastGood = Date.distantPast
    @ObservationIgnored private var failures = 0

    // MARK: Reading

    func start() {
        guard helper == nil, let script = Bundle.main.path(forResource: "nowplaying", ofType: "js") else { return }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "JavaScript", script]
        process.environment = [:]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        buffer = LineBuffer()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            Task { @MainActor in self?.receive(data) }
        }
        process.terminationHandler = { [weak self] _ in Task { @MainActor in self?.helperStopped() } }
        do { try process.run(); helper = process } catch { helperStopped() }
    }

    func stop() {
        helper?.terminationHandler = nil
        helper?.terminate()
        helper = nil
    }

    private func helperStopped() {
        helper = nil
        failures += 1
        nowPlaying = nil
        isAvailable = failures < 5
        onChange()
        Task { try? await Task.sleep(for: .seconds(min(60, 1 << min(failures, 6)))); start() }
    }

    private func receive(_ data: Data) {
        guard let lines = buffer.append(data) else { helper?.terminate(); return }
        for line in lines { if let report = SystemReport.decode(line) { accept(report) } }
    }

    func accept(_ report: SystemReport, at now: Date = .now) {
        let works = report.error != true
        if works { failures = 0 }
        if isAvailable != works { isAvailable = works }
        // Our own files also show up here; LocalPlayer already covers those.
        let incoming = report.app == Bundle.main.bundleIdentifier ? nil : report.nowPlaying(at: now)
        if shouldHold(shown: nowPlaying, incoming: incoming, shownFor: now.timeIntervalSince(lastGood)) { return }
        lastGood = now
        if let incoming, let nowPlaying { guard !nowPlaying.matches(incoming, at: now) else { return } }
        else if incoming == nil && nowPlaying == nil { return }
        nowPlaying = incoming
        onChange()
    }

    // MARK: Control

    private enum Command: Int32 { case play = 0, pause = 1, toggle = 2, next = 4, previous = 5 }
    private typealias SendCommand = @convention(c) (Int32, CFDictionary?) -> Bool
    private typealias SetElapsed = @convention(c) (Double) -> Void

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW).flatMap { dlsym($0, name) }
    }
    @ObservationIgnored private lazy var sendCommand = Self.symbol("MRMediaRemoteSendCommand").map { unsafeBitCast($0, to: SendCommand.self) }
    @ObservationIgnored private lazy var setElapsed = Self.symbol("MRMediaRemoteSetElapsedTime").map { unsafeBitCast($0, to: SetElapsed.self) }

    private func send(_ command: Command) { _ = sendCommand?(command.rawValue, nil) }
    func playPause() { send(nowPlaying?.isPlaying == true ? .pause : .play) }
    func pause() { send(.pause) }
    func next() { send(.next) }
    func previous() { send(.previous) }
    func seek(to seconds: Double) { setElapsed?(seconds) }
    func setVolume(_ value: Int) {}
}
