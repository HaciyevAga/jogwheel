import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

/// Off by default. Set AUDIO_DIR to a folder of tagged songs, SNAPSHOT_DIR to save pictures of the screens.
nonisolated private func folder(_ name: String) -> URL? { ProcessInfo.processInfo.environment[name].map { URL(fileURLWithPath: $0) } }

@Suite(.serialized) struct ManualChecks {
    @Test(.enabled(if: folder("AUDIO_DIR") != nil)) func everyFormatReadsAndPlays() async throws {
        let tracks = AudioTags.scan([folder("AUDIO_DIR")!], known: [:])
        #expect(!tracks.isEmpty)
        for t in tracks.sorted(by: { $0.path < $1.path }) {
            let player = LocalPlayer()
            player.setVolume(0)
            player.play([t], startAt: 0, shuffled: false)
            print("AUDIO", (t.path as NSString).lastPathComponent, "|", t.title, "|", t.artist, "|", t.album, "|", t.number, "|", clock(t.duration), "| art", await AudioTags.artwork(path: t.path)?.count ?? 0, "| plays", player.nowPlaying?.isPlaying ?? false)
            player.stop()
        }
    }

    @Test(.enabled(if: folder("SNAPSHOT_DIR") != nil)) func pictures() throws {
        let model = PlayerModel()
        let names = [("Harbour Lights", "Mara Quill", "Low Tide"), ("Ağ gəmi", "Dəniz", "Xəzər"), ("A Very Long Song Title That Keeps Going Past the Edge", "Somebody", "Album"), ("Compass", "Mara Quill", "Low Tide"),
                     ("Fog Signal", "The Pilots", "North"), ("Knots", "The Pilots", "North"), ("Lanterns", "Mara Quill", "Low Tide"), ("Undertow", "Dəniz", "Xəzər")]
        model.library.show(names.enumerated().map { Track(path: "/\($0)", modified: 0, title: $1.0, artist: $1.1, album: $1.2, number: $0, duration: 200) })
        func shot(_ name: String) throws {
            let view = NSHostingView(rootView: DeviceView(model: model))
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: DeviceView.size), styleMask: .borderless, backing: .buffered, defer: false)
            window.contentView = view
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.3)
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])!.write(to: folder("SNAPSHOT_DIR")!.appending(path: name + ".png"))
        }
        model.turn(1)
        try shot("1-main")
        model.open(.songs); model.turn(5)
        try shot("2-songs")
        model.system.accept(SystemReport(app: "browser", playing: true, title: "Harbour Lights", artist: "Mara Quill", album: "Low Tide", duration: 213, elapsed: 80, age: 0))
        model.open(.nowPlaying)
        try shot("3-playing")
        model.press(.menu); model.open(.settings)
        try shot("4-settings")
        model.press(.menu); model.open(.spotify)
        try shot("5-spotify")
    }
}
