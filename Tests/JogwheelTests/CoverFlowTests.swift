import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

@Suite(.timeLimit(.minutes(1))) struct CoverFlowTests {
    func model(_ songs: [Track]) -> PlayerModel { let model = PlayerModel(); model.library.show(songs); return model }
    func albums(_ count: Int, in folder: String = "") -> [Album] { (0..<count).map { Album(name: "\($0)", songs: [Track(path: "\(folder)/\($0)/1.mp3", modified: 0, title: "", artist: "", album: "\($0)", number: 1, duration: 1)]) } }

    @Test func albumsAreInTheOrderOfTheirArtists() {
        let model = model([track("a", by: "Zara", on: "Arrival"), track("b", by: "Mara", on: "Salt"), track("c", by: "Mara", on: "Low Tide"), track("d", by: "2Pac", on: "Best")])
        model.open(.browse(.coverFlow))
        #expect(model.rows.map(\.title) == ["Low Tide", "Salt", "Arrival", "Best"] && model.rows.map(\.detail) == ["Mara", "Mara", "Zara", "2Pac"])
    }
    @Test func theCentreButtonTurnsTheCoverAround() {
        let model = model([track("One", on: "Salt", 1), track("Two", on: "Salt", 2), track("Three", on: "Low Tide")])
        model.open(.browse(.coverFlow))
        let page = model.path.pages
        model.press(.next); model.press(.next); #expect(model.path.selected == 1)  // the buttons flip through the covers, up to the last
        model.press(.previous); #expect(model.hold(.next) && model.path.selected == 1)
        model.press(.select)
        #expect(model.turnedAlbum?.album.name == "Salt" && model.rows.map(\.title) == ["One", "Two"])
        #expect(model.path.pages == page && model.path.isCoverFlow)  // it turns, nothing slides
        model.turn(1); #expect(model.turnedAlbum?.selected == 1 && model.path.row(of: .browse(.coverFlow)) == 1)
        model.press(.menu); #expect(model.turnedAlbum == nil && model.path.screen == .browse(.coverFlow) && model.path.selected == 1)
        model.press(.menu); #expect(model.path.screen == .main)
        #expect(model.highlighted?.plays == nil)
    }
    @Test func coversStandWhereTheyDoOnTheRealOne() {
        #expect(CoverPlace(0).hinge == 45 && CoverPlace(0).angle == 0)
        #expect(abs(CoverPlace(1).hinge - 74) < 0.001 && abs(CoverPlace(-3).hinge + 114) < 0.001)
        // Nothing jumps on the way, not even in the middle, where the hinge changes sides.
        func corners(_ distance: Double) -> [Double] { let t = CoverPlace(distance).transform; return [t.m11 * 45, t.m13 * 45, t.m41, t.m43] }
        for step in -500..<500 {
            let distance = Double(step) / 100
            #expect(zip(corners(distance), corners(distance + 0.01)).allSatisfy { abs($0 - $1) < 2.5 }, "\(distance)")
        }
        #expect([0, 44, 60, 80, 100, -60, -100].map(CoverPlace.album) == [0, 0, 1, 2, 3, -1, -3])
    }
    @Test func theCoversGlideAndThenRest() {
        for goal in [1.0, 5, 900] {
            var glide = Glide(at: 0), last = 0.0, steps = 0
            glide.target = goal
            while !glide.isResting, steps < 1000 { glide.move(1 / 60); steps += 1; #expect(glide.position >= last && glide.position <= goal); last = glide.position }
            #expect(glide.position == goal && steps < 90)  // there within a second and a half, without going too far
        }
    }
    @Test func aThousandAlbumsNeedTenLayersAndAFewPictures() async throws {
        let covers = FlowCovers(), albums = albums(1000, in: "/nowhere"), stage = CoverRow.Stage(covers: covers, at: 0)
        for place in stride(from: 0, to: 1000, by: 7) {
            stage.show(albums, place, jumps: true)
            #expect(stage.layerCount <= 10)
            try await Task.sleep(for: .milliseconds(1))
        }
        while covers.pictures[albums[994].songs[0].path] == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(covers.pictures.count <= FlowCovers.keeps + 13)
        stage.show(Array(albums.prefix(3)), 2, jumps: true); #expect(stage.layerCount == 3)
        stage.show([], 0, jumps: true); #expect(stage.layerCount == 0)
    }
    @Test func nothingRunsAtRest() async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 226, height: 154), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let stage = CoverRow.Stage(covers: FlowCovers(), at: 0), albums = albums(20, in: "/nowhere")
        stage.show(albums, 0, jumps: false)
        window.contentView = stage
        #expect(stage.link?.isPaused == true)
        stage.show(albums, 3, jumps: false); #expect(stage.link?.isPaused == false)
        stage.show(albums, 3, jumps: true); #expect(stage.link?.isPaused == true && stage.glide.position == 3)
        window.contentView = nil
        #expect(stage.link == nil)
    }
    /// The mirror image starts where the cover ends, and fades.
    @Test func coversAreSquareWithAReflection() throws {
        let page = CGContext(data: nil, width: 200, height: 100, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        page.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); page.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        let picture = NSBitmapImageRep(cgImage: try #require(FlowCovers.reflected(page.makeImage()!)))
        #expect(picture.pixelsWide == 180 && picture.pixelsHigh == 234)
        func alpha(_ y: Int) -> Double { picture.colorAt(x: 2, y: y)!.alphaComponent }
        #expect(alpha(0) == 1 && alpha(179) == 1 && alpha(182) < 0.45 && alpha(182) > 0.3 && alpha(231) < 0.05)
    }

    /// Spins through 1,000 albums with real covers, and then rests. Takes half a minute, with the player on the screen:
    ///
    ///     COVER_FLOW_CHECK=1 swift test -c release -Xswiftc -enable-testing --filter howSmooth
    @Test(.enabled(if: ProcessInfo.processInfo.environment["COVER_FLOW_CHECK"] != nil)) func howSmooth() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        // Large pictures, like those people have.
        let pictures = (0..<20).map { i in
            let view = ImageRenderer(content: LinearGradient(colors: [Color(hue: Double(i) / 20, saturation: 0.8, brightness: 0.9), .black], startPoint: .top, endPoint: .bottom)
                .overlay { Text("\(i)").font(.system(size: 700, weight: .bold)).foregroundStyle(.white) }.frame(width: 1200, height: 1200))
            return NSBitmapImageRep(cgImage: view.cgImage!).representation(using: .jpeg, properties: [:])!
        }
        for i in 0..<1000 {
            let album = folder.appending(path: "\(i)")
            try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
            try pictures[i % 20].write(to: album.appending(path: "cover.jpg"))
        }
        let model = PlayerModel(), window = DevicePanel(model: model)
        model.library.show((0..<1000).flatMap { i in (1...12).map { Track(path: folder.appending(path: "\(i)/\($0).mp3").path, modified: 0, title: "Song \($0)", artist: "Artist \(i / 3)", album: "Album \(i)", number: $0, duration: 200) } })
        // Otherwise a Mac with Reduce Motion would measure covers that jump.
        window.contentView = NSHostingView(rootView: DeviceView(model: model).environment(\._accessibilityReduceMotion, false))
        model.open(.browse(.coverFlow))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .seconds(2))

        func processor() -> Double { var use = rusage(); getrusage(RUSAGE_SELF, &use); return Double(use.ru_utime.tv_sec + use.ru_stime.tv_sec) + Double(use.ru_utime.tv_usec + use.ru_stime.tv_usec) / 1e6 }
        let frames = Frames()
        let link = window.contentView!.displayLink(target: frames, selector: #selector(Frames.tick))
        func measure(_ name: String, seconds: Double, _ step: (Int) -> Void) async throws {
            link.isPaused = false; frames.late = []
            let used = processor(), start = ContinuousClock.now
            var i = 0
            while ContinuousClock.now - start < .seconds(seconds) { step(i); i += 1; try await Task.sleep(for: .milliseconds(16)) }
            let late = frames.late.sorted(), took = (processor() - used) / seconds * 100
            print("COVERS \(name): frames \(late.count), middle \(ms(late, 0.5)), slowest 1% \(ms(late, 0.99)), worst \(ms(late, 1)) ms; processor \(Int(took))%; at \(model.path.selected)")
        }
        func ms(_ times: [Double], _ share: Double) -> String { times.isEmpty ? "-" : String(format: "%.1f", times[min(times.count - 1, Int(Double(times.count) * share))] * 1000) }
        link.add(to: .main, forMode: .common)
        func row(in view: NSView) -> CoverRow.Stage? { view as? CoverRow.Stage ?? view.subviews.lazy.compactMap(row).first }
        let stage = try #require(row(in: window.contentView!))
        model.turn(3)
        try await Task.sleep(for: .milliseconds(60))
        #expect(!stage.glide.isResting)  // it glides
        try await measure("slow turns", seconds: 4) { if $0 % 10 == 0 { model.spin(1) } }
        try await measure("fast spins", seconds: 4) { i in if i % 2 == 0 { model.spin((i / 120) % 2 == 0 ? 1 : -1) } }
        try await measure("turning around", seconds: 4) { i in if i % 40 == 0 { model.press((i / 40) % 2 == 0 ? .select : .menu) } }
        link.invalidate()
        try await Task.sleep(for: .seconds(2))
        #expect(stage.glide.isResting && stage.link?.isPaused == true)
        let used = processor()
        try await Task.sleep(for: .seconds(8))
        print("COVERS at rest: processor \(String(format: "%.2f", (processor() - used) / 8 * 100))%")
    }

    /// How long the main thread took from one frame to the next.
    final class Frames: NSObject {
        var late: [Double] = []
        private var last = 0.0
        @objc func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if last > 0, now - last < 1 { late.append(now - last) }
            last = now
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct SlideshowTests {
    /// An album in its own folder, with a cover of its own width so that it can be recognized.
    func album(_ width: Int, in folder: URL, cover: Bool = true) throws -> Album {
        let place = folder.appending(path: "\(width)")
        if cover {
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
            let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            try picture.representation(using: .png, properties: [:])!.write(to: place.appending(path: "cover.png"))
        }
        return Album(name: "\(width)", songs: [Track(path: place.appending(path: "1.mp3").path, modified: 0, title: "", artist: "", album: "", number: 1, duration: 1)])
    }

    @Test func everyCoverComesOnceBeforeAnyComesAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let slides = Slideshow(), albums = try (20..<25).map { try album($0, in: folder) } + (30..<33).map { try album($0, in: folder, cover: false) }
        slides.use(albums)
        #expect(!slides.isEmpty)
        for _ in 1...2 {
            var seen: Set<Int> = []
            for _ in 1...5 { await slides.next(); seen.insert(try #require(slides.picture).width) }
            #expect(seen == Set(20..<25))  // the albums without a cover are passed over
            slides.use(albums)  // drawing the menu again changes nothing
            slides.use([]); #expect(slides.isEmpty && slides.picture == nil)
            slides.use(albums)
        }
    }
    @Test func withoutCoversTheCurrentSongsCoverStays() async throws {
        let slides = Slideshow()
        slides.use(try (1...40).map { try album($0, in: URL(filePath: "/nowhere"), cover: false) })
        await slides.next()
        #expect(slides.isEmpty && slides.picture == nil)
    }
}
