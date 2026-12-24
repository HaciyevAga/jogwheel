import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

@Suite struct WheelTests {
    @Test func crossingTheTopDoesNotJump() {
        var wheel = WheelTracker(at: .pi - 0.05)
        #expect(wheel.move(to: -.pi + 0.05) == 0)
        #expect(wheel.travelled < 0.11)
    }
    @Test func fullTurnIs24StepsEitherWay() {
        for sign in [1.0, -1.0] {
            var wheel = WheelTracker(at: 0), steps = 0
            for i in 1...360 { steps += wheel.move(to: (sign * Double(i) * .pi / 180).remainder(dividingBy: 2 * .pi)) }
            #expect(abs(steps - Int(sign) * 24) <= 1)
        }
    }
    @Test func buttonsAreWhereTheyLook() {
        #expect(WheelGeometry.button(x: 0, y: 0, radius: 95) == .select)
        #expect(WheelGeometry.button(x: 0, y: -61, radius: 95) == .menu)
        #expect(WheelGeometry.button(x: 0, y: 61, radius: 95) == .playPause)
        #expect(WheelGeometry.button(x: 61, y: 0, radius: 95) == .next)
        #expect(WheelGeometry.button(x: -61, y: 0, radius: 95) == .previous)
        #expect(WheelGeometry.button(x: 90, y: 90, radius: 95) == nil)
        #expect(WheelGeometry.angle(x: 1, y: 0) > 0)  // right of top is clockwise
    }
}

@Suite struct WheelSpeedTests {
    /// Rows moved by turning at a steady rate for `seconds`.
    func rows(perSecond rate: Double, seconds: Double = 1, of count: Int, speed: inout WheelSpeed, from start: Double = 0) -> [Int] {
        (0..<Int(rate * seconds)).map { speed.rows(for: 1, at: start + Double($0) / rate, of: count) }
    }
    @Test func slowTurnsMoveOneRowAtATime() {
        var speed = WheelSpeed()
        #expect(rows(perSecond: 12, seconds: 3, of: 5000, speed: &speed).allSatisfy { $0 == 1 })
    }
    @Test func fastSpinsCrossLongListsOnly() {
        var speed = WheelSpeed()
        let long = rows(perSecond: 48, of: 2000, speed: &speed)
        #expect(long.first == 1 && long.reduce(0, +) > 300)
        speed = WheelSpeed()
        #expect(rows(perSecond: 48, of: 20, speed: &speed).allSatisfy { $0 == 1 })
    }
    @Test func pausingOrTurningBackIsPreciseAgain() {
        var speed = WheelSpeed()
        #expect(rows(perSecond: 48, of: 2000, speed: &speed).last! > 4)
        #expect(speed.rows(for: 1, at: 1.5, of: 2000) == 1)
        _ = rows(perSecond: 48, of: 2000, speed: &speed, from: 2)
        #expect(speed.rows(for: -1, at: 3, of: 2000) == -1)
    }
    @Test func clicksOnlyWhenSomethingMoves() {
        let model = PlayerModel(), last = model.rows.count - 1
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(1); #expect(clicks == 1)
        model.turn(99); #expect(clicks == 2)
        model.turn(1); #expect(clicks == 2)  // already at the end
        model.clicks = false
        defer { model.clicks = true }
        model.turn(-1); #expect(clicks == 2 && model.path.selected == last - 1)
    }
}

/// Sends real mouse events through a real window.
@Suite struct WheelInputTests {
    @Test func draggingTurnsAndClickingPresses() {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 190, height: 190), styleMask: .borderless, backing: .buffered, defer: false)
        window.isMovableByWindowBackground = true
        let wheel = WheelInput.InputView(frame: NSRect(x: 0, y: 0, width: 190, height: 190))
        window.contentView = wheel
        var steps = 0, presses: [WheelButton] = []
        wheel.onTurn = { steps += $0 }
        wheel.onPress = { presses.append($0) }
        var held: WheelButton?
        wheel.onHold = { held = $0 }
        // Degrees clockwise from the top; window coordinates point up.
        func send(_ type: NSEvent.EventType, _ degrees: Double, _ distance: Double = 75) {
            let a = degrees * .pi / 180
            let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 95 + sin(a) * distance, y: 95 + cos(a) * distance), modifierFlags: [], timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch type { case .leftMouseDown: wheel.mouseDown(with: event); case .leftMouseUp: wheel.mouseUp(with: event); default: wheel.mouseDragged(with: event) }
        }
        let origin = window.frame.origin
        send(.leftMouseDown, 0)
        #expect(held == .menu)
        for d in stride(from: 5.0, through: 92, by: 3) { send(.leftMouseDragged, d) }
        send(.leftMouseUp, 92)
        #expect(steps == 6 && presses.isEmpty && held == nil)  // turning is not pressing
        for (degrees, distance) in [(0.0, 61.0), (90, 61), (180, 61), (270, 61), (0, 5)] { send(.leftMouseDown, degrees, distance); send(.leftMouseUp, degrees, distance) }
        #expect(presses == [.menu, .next, .playPause, .previous, .select] && held == nil)
        #expect(window.frame.origin == origin && wheel.hitTest(NSPoint(x: 3, y: 3)) == nil)
    }
    @Test func keepingAButtonDownRepeatsAndIsNotAPress() async throws {
        let wheel = WheelInput.InputView(frame: NSRect(x: 0, y: 0, width: 190, height: 190))
        var held: [WheelButton] = [], presses: [WheelButton] = [], answer = true
        wheel.onLongPress = { held.append($0); return answer }
        wheel.onPress = { presses.append($0) }
        func send(_ type: NSEvent.EventType) {
            let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: 170, y: 95), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            if type == .leftMouseDown { wheel.mouseDown(with: event) } else { wheel.mouseUp(with: event) }
        }
        func wait(for count: Int) async throws { for _ in 0..<100 where held.count < count { try await Task.sleep(for: .milliseconds(50)) } }
        send(.leftMouseDown); try await wait(for: 2); send(.leftMouseUp)
        #expect(held.count >= 2 && Set(held) == [.next] && presses.isEmpty)
        held = []; answer = false
        send(.leftMouseDown); try await wait(for: 1); send(.leftMouseUp)
        #expect(held == [.next] && presses == [.next])  // nothing to repeat, so it counts as a press
    }
}

@Suite struct MenuTests {
    @Test func backReturnsToTheSameRow() {
        var path = MenuPath()
        path.move(by: 3, of: 5)
        path.open(.settings)
        #expect(path.selected == 0)
        path.back()
        #expect(path.screen == .main && path.selected == 3)
        path.back()
        #expect(path.screen == .main)
    }
    @Test func selectionStaysInside() {
        var path = MenuPath()
        path.move(by: 99, of: 5); #expect(path.selected == 4)
        path.move(by: -99, of: 5); #expect(path.selected == 0)
        path.move(by: 1, of: 0); #expect(path.selected == 0)
    }
    @Test func mainMenuFitsWithoutScrolling() {
        let model = PlayerModel()
        #expect(model.rows.map(\.title) == ["Music", "Playlists", "Videos", "Photos", "Extras", "Settings", "Shuffle Songs", "Now Playing"])
        #expect(model.rows.count <= model.path.fits)
    }
    @Test func mainMenuItemsCanBeAddedAndRemoved() {
        // Saving the standard menu would count as a choice, and hide later changes to it.
        func forget() { ["mainMenu", "mainMenuOffered"].forEach(UserDefaults.standard.removeObject) }
        forget()
        defer { forget() }
        let model = PlayerModel()
        func choose(_ title: String) { model.rows.first { $0.title == title }!.action() }
        model.open(.mainMenu)
        #expect(!model.rows.contains { $0.title == "Settings" })
        choose("Spotify"); choose("Source"); choose("Extras"); choose("Notes")
        #expect(PlayerModel().rows.map(\.title) == ["Music", "Playlists", "Videos", "Photos", "Spotify", "Source", "Notes", "Settings", "Shuffle Songs", "Now Playing"])  // remembered
    }
    @Test func newItemsAppearInAMenuSavedByAnEarlierVersion() {
        func forget() { ["mainMenu", "mainMenuOffered"].forEach(UserDefaults.standard.removeObject) }
        forget()
        defer { forget() }
        // 0.1 and 0.2 saved only this, and had no Videos, Photos or Extras. Playlists was switched off by hand.
        UserDefaults.standard.set(["music", "albums", "settings", "nowPlaying"], forKey: "mainMenu")
        let model = PlayerModel()
        #expect(model.rows.map(\.title) == ["Music", "Albums", "Videos", "Photos", "Extras", "Settings", "Now Playing"])
        model.open(.mainMenu)
        model.rows.first { $0.title == "Extras" }!.action()
        model.rows.first { $0.title == "Games" }!.action()
        #expect(PlayerModel().rows.map(\.title) == ["Music", "Albums", "Videos", "Photos", "Games", "Settings", "Now Playing"])  // off stays off
    }
    @Test func theServicesAreInSettings() {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.open(.settings)
        let row = model.rows.first { $0.title == "Apple Music" }!
        #expect(row.opens && model.rows.contains { $0.title == "Spotify" })
        row.action()
        #expect(model.path.screen == .appleMusic)
        model.press(.menu)
        #expect(model.path.screen == .settings)
    }
    @Test func browsingNeverOpensMusic() {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"))
        model.open(.appleMusic)
        #expect(model.rows.map(\.title) == ["Open Apple Music"] && model.note != nil)
        model.open(.playlists)
        #expect(model.rows.first?.title == "Open Apple Music")
    }
    @Test func selectedRowIsAlwaysVisible() {
        for count in 0...20 {
            var path = MenuPath()
            for step in [1, 1, 5, -2, 9, 99, -1, -7, -99, 3] {
                path.move(by: step, of: count)
                let top = path.top(of: count)
                #expect(top >= 0 && path.selected >= top && path.selected < top + path.fits)
                #expect(top == 0 || top + path.fits <= count)
            }
        }
    }
    @Test func listsScrollOnlyAtTheEdges() {
        var path = MenuPath()
        path.move(by: 7, of: 20); #expect(path.top(of: 20) == 0)
        path.move(by: 1, of: 20); #expect(path.top(of: 20) == 1)
        path.move(by: -7, of: 20); #expect(path.top(of: 20) == 1)
        path.move(by: -1, of: 20); #expect(path.top(of: 20) == 0)
        path.move(by: 99, of: 20); #expect(path.top(of: 20) == 12)
        #expect(path.top(of: 9) == 1)  // the list got shorter
    }
    @Test func albumListsShowFourTallRows() {
        for screen in [Screen.albums, .artist("Mara")] {
            var path = MenuPath()
            path.open(screen)
            path.move(by: 3, of: 20); #expect(path.top(of: 20) == 0)
            path.move(by: 1, of: 20); #expect(path.top(of: 20) == 1)
            path.open(.album("North", by: nil))
            path.move(by: 7, of: 20); #expect(path.top(of: 20) == 0)
            path.back(); #expect(path.top(of: 20) == 1 && path.selected == 4)
        }
    }
}

@Suite struct AlbumListTests {
    func song(_ artist: String, _ album: String, _ number: Int, in folder: String = "") -> Track { Track(path: "\(folder)/\(album)\(number).mp3", modified: 0, title: "", artist: artist, album: album, number: number, duration: 1) }

    @Test func rowsNameTheArtistOrCountTheSongs() {
        let model = PlayerModel()
        model.library.show([song("Mara", "Low Tide", 2), song("Pilots", "Low Tide", 1), song("Mara", "Solo", 1), song("Mara", "Low Tide", 3)])
        model.open(.albums)
        #expect(model.rows.map(\.title) == ["Low Tide", "Solo"] && model.rows.map(\.detail) == ["Various Artists", "Mara"])
        #expect(model.rows.map { $0.cover?.number } == [1, 1])  // the album's first song has its cover
        model.open(.artist("Mara"))
        #expect(model.rows.map(\.title) == ["All Songs", "Low Tide", "Solo"] && model.rows.map(\.detail) == ["", "2 Songs", "1 Song"])
        model.press(.select)
        #expect(model.path.screen.title == "Mara" && model.rows.count == 3)
        model.open(.artists)
        #expect(model.rows.allSatisfy { $0.cover == nil })
    }
    @Test func coversAreKeptSmall() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 900, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        try picture.representation(using: .png, properties: [:])!.write(to: folder.appending(path: "cover.png"))
        let covers = SmallCovers(), song = song("Mara", "Low Tide", 1, in: folder.path)
        await covers.load(song)
        let small = try #require(covers.images[song] ?? nil)
        #expect(small.size.width == small.size.height && small.size.width < 100)
        // Kept: the file isn't read again.
        try FileManager.default.removeItem(at: folder)
        await covers.load(song)
        #expect(covers.images[song] == small)
    }
    @Test func aMissingCoverIsRemembered() async {
        let covers = SmallCovers(), song = song("Mara", "Low Tide", 1, in: "/nowhere")
        #expect(covers.images[song] == nil)
        await covers.load(song)
        #expect(covers.images[song] == .some(nil))
    }
}

/// Music > Playlists: the user's files, Apple Music and Spotify in one list.
@Suite(.timeLimit(.minutes(1))) struct PlaylistsTests {
    let song = Track(path: "/a", modified: 0, title: "Compass", artist: "", album: "", number: 0, duration: 1)
    // Stands in for Music, because it always runs. Nothing here talks to it.
    func music(_ names: [String]) -> AppleMusicApp { AppleMusicApp(bundleID: "com.apple.finder", playlists: names.map { .init(id: $0, name: $0) }) }

    @Test func everythingIsInOneList() async {
        let spotify = FakeSpotify(), model = spotify.model(music: music(["Road Trip", "Focus"]))
        model.library.show([song])
        model.open(.music)
        #expect(model.rows.map(\.title) == ["Cover Flow", "Playlists", "Artists", "Albums", "Songs", "Genres", "Composers", "Audiobooks", "Search", "Add Music…"])
        model.open(.playlists)
        let load = await spotify.start { await model.account.loadPlaylists() }
        #expect(model.note == "Loading…")
        spotify.reply(to: "me/playlists", 200, FakeSpotify.playlists); await load.value
        #expect(model.rows.map(\.title) == ["My Files", "On-The-Go", "Road Trip", "Focus", "Liked Songs", "Party"] && model.note == nil)
        #expect(model.rows.map(\.detail) == ["", "", "Apple", "Apple", "Spotify", "Spotify"])
        // Choosing one opens it, whatever service it is from.
        let songs = await spotify.start { model.rows[5].action() }
        #expect(model.path.screen.title == "Party")
        spotify.reply(to: "playlists/party", 200, FakeSpotify.song); await songs.value
        model.press(.menu)
        #expect(model.path.screen == .playlists)
    }
    /// Whoever has just connected Spotify looks for their playlists in the main menu.
    @Test func playlistsAreOnePressAwayFromTheMainMenu() async throws {
        let spotify = FakeSpotify(), model = spotify.model()
        model.move(to: try #require(model.rows.firstIndex { $0.title == "Playlists" }))
        _ = await spotify.start { model.press(.select) }
        spotify.reply(to: "me/playlists", 200, FakeSpotify.playlists)
        while model.account.playlistsLoad.isLoading { await Task.yield() }
        #expect(model.path.screen == .playlists && model.rows.contains { $0.title == "Party" })
    }
    @Test func oneServiceNeedsNoTags() {
        let model = PlayerModel(music: AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app"), account: SpotifyLibrary(access: ("token", .distantFuture)))
        model.open(.playlists)
        #expect(model.rows.map(\.title) == ["Open Apple Music", "Liked Songs"] && model.rows.allSatisfy { $0.detail.isEmpty })
    }
    @Test func aServiceThatFailsLeavesTheOtherAlone() async {
        let spotify = FakeSpotify(), model = spotify.model(music: music(["Road Trip"]))
        model.open(.playlists)
        let load = await spotify.start { await model.account.loadPlaylists() }
        spotify.reply(to: "me/playlists", 500); await load.value
        #expect(model.rows.map(\.title) == ["Road Trip", "Liked Songs", "Spotify"])  // the last one says what is wrong
    }
    @Test func lateArrivalsDontMoveTheSelection() {
        var path = MenuPath()
        path.open(.playlists)
        path.insert(10, at: 1, in: .playlists); #expect(path.selected == 0)
        path.select(3, of: 9)
        path.insert(10, at: 1, in: .playlists); #expect(path.selected == 13 && path.top(of: 19) == 10)  // looks the same as before
        path.insert(5, at: 14, in: .playlists); #expect(path.selected == 13)
        path.open(.liked)
        path.insert(-4, at: 1, in: .playlists); #expect(path.selected == 0)
        path.back(); #expect(path.selected == 9)
    }
}

/// Play on a highlighted row: albums and playlists start as a whole, everything else pauses and resumes.
@Suite(.timeLimit(.minutes(1))) struct PlayButtonTests {
    func song(_ title: String, _ artist: String, _ album: String, _ number: Int) -> Track { Track(path: "/\(title)", modified: 0, title: title, artist: artist, album: album, number: number, duration: 1) }
    /// Finder stands in for Music, because it always runs. It is never asked anything, so these tests look at what Play would start.
    func model(_ spotify: FakeSpotify) -> PlayerModel {
        let model = spotify.model(music: AppleMusicApp(bundleID: "com.apple.finder", playlists: [.init(id: "road", name: "Road Trip")]))
        model.library.show([song("Undertow", "Mara", "Low Tide", 2), song("Compass", "Mara", "Low Tide", 1), song("Duet", "Pilots", "Low Tide", 3), song("Knots", "Pilots", "North", 1)])
        return model
    }

    @Test func albumsPlayInTheirOwnOrder() {
        let model = model(FakeSpotify())
        func titles(_ row: Row) -> [String]? { if case .files(let songs) = row.plays { songs.map(\.title) } else { nil } }
        model.open(.albums)
        #expect(model.rows.map(titles) == [["Compass", "Undertow", "Duet"], ["Knots"]])
        model.open(.artist("Mara"))
        #expect(model.rows.map(titles) == [["Compass", "Undertow"], ["Compass", "Undertow"]])  // all songs, then the album
    }
    @Test func playlistsPlayWhateverServiceTheyAreFrom() async {
        let spotify = FakeSpotify(), model = model(spotify)
        model.open(.playlists)
        let load = await spotify.start { await model.account.loadPlaylists() }
        spotify.reply(to: "me/playlists", 200, FakeSpotify.playlists); await load.value
        let party = Playable.spotify("spotify:playlist:4uLU6hMCjMI75M1A2tKUQC")
        #expect(model.rows.map(\.title) == ["My Files", "On-The-Go", "Road Trip", "Liked Songs", "Party"])
        #expect(model.rows.map(\.plays) == [.files(model.library.songs), nil, .appleMusic("road"), nil, party])
        model.open(.appleMusic); #expect(model.rows.map(\.plays) == [.appleMusic("road")])
        model.open(.spotify); #expect(model.rows.map(\.plays) == [nil, party])
    }
    @Test func otherRowsStartNothing() {
        let model = model(FakeSpotify())
        for screen in [.main, .music, .artists, .songs, .album("Low Tide", by: nil), .applePlaylist(id: "road", name: ""), FakeSpotify.screen("party"), .liked, .source, .settings, .about, .color, .mainMenu] as [Screen] {
            model.open(screen)
            #expect(model.rows.allSatisfy { $0.plays == nil }, "\(screen)")
        }
    }
    @Test func pressingPlayStartsTheHighlightedAlbum() {
        let model = model(FakeSpotify()), before = model.choice
        defer { model.choice = before }
        model.choice = .files
        model.open(.songs)
        model.press(.playPause)
        #expect(model.path.screen == .songs && model.message == nil)
        model.open(.albums)
        model.press(.playPause)
        // These songs don't exist, so getting this far is how it shows.
        #expect(model.path.screen == .nowPlaying && model.message?.hasPrefix("These files won't open") == true)
    }
}

@Suite struct ButtonTests {
    func playing(_ model: PlayerModel, app: String = "browser") {
        model.system.accept(SystemReport(app: app, playing: false, title: "T", artist: "", album: "", duration: 200, elapsed: 50, age: 0))
    }
    @Test func holdingMenuGoesHome() {
        let model = PlayerModel()
        model.move(to: 2)
        #expect(!model.hold(.menu))  // already there, so it stays a press
        model.open(.settings); model.open(.mainMenu)
        #expect(model.hold(.menu) && model.path.screen == .main && model.path.selected == 2)
    }
    @Test func holdingNextMovesThroughTheSong() {
        let model = PlayerModel()
        #expect(!model.hold(.next))  // nothing plays
        playing(model)
        #expect(model.hold(.next) && model.hold(.next) && model.scrubTarget == 60)
        #expect(model.hold(.previous) && model.scrubTarget == 55)
        #expect(!model.hold(.select))
    }
    @Test func holdSwitchStopsEverything() {
        let model = PlayerModel()
        playing(model)
        model.isLocked = true
        model.turn(1); model.press(.select)
        #expect(model.path.screen == .main && model.path.selected == 0 && model.message != nil)
        #expect(!model.hold(.next) && model.scrubTarget == nil)
        model.isLocked = false
        model.turn(1)
        #expect(model.path.selected == 1)
    }
    @Test func centreButtonCyclesWhatTheWheelChanges() {
        let model = PlayerModel(), before = (model.choice, model.files.shuffle, model.files.volume!)
        defer { model.choice = before.0; model.files.shuffle = before.1; model.files.setVolume(before.2) }
        model.choice = .files
        model.files.shuffle = .off
        model.files.setVolume(50)
        model.open(.nowPlaying)
        model.turn(1); #expect(model.bar == .volume && model.volume == 53)
        model.press(.select); #expect(model.bar == .position)
        model.press(.select); #expect(model.bar == .shuffle)
        var clicks = 0
        model.playClick = { clicks += 1 }
        model.turn(1); #expect(model.files.shuffle == .songs)
        model.turn(1); #expect(model.files.shuffle == .albums && clicks == 2)
        model.turn(1); #expect(model.files.shuffle == .albums && clicks == 2)  // already at the end
        model.turn(-9); #expect(model.files.shuffle == .songs)  // a flick doesn't skip the middle one
        model.turn(-1); #expect(model.files.shuffle == .off && model.volume == 53)
        model.press(.menu); #expect(model.bar == .progress && model.path.screen == .nowPlaying)
        model.press(.menu); #expect(model.path.screen == .main)
    }
    @Test func withoutAVolumeTheWheelMovesThroughTheSong() {
        let model = PlayerModel()
        playing(model)
        model.open(.nowPlaying); model.press(.select)
        #expect(model.volume == nil && model.bar == .progress)
        model.turn(1); #expect(model.scrubTarget == 55)
    }
    @Test func fastSpinsShowTheLetter() {
        let model = PlayerModel()
        model.library.show((0..<520).map { Track(path: "\($0)", modified: 0, title: "\(Character(UnicodeScalar(97 + $0 / 20)!)) \($0)", artist: "", album: "", number: 0, duration: 1) })
        model.open(.songs)
        model.spin(1, at: 0); #expect(model.letter == nil)
        for i in 1...40 { model.spin(1, at: Double(i) / 48) }
        #expect(model.letter == model.library.songs[model.path.selected].title.prefix(1).uppercased())
    }
}

@Suite struct BatteryTests {
    func source(_ left: Int, _ state: String, charging: Bool) -> [String: Any] {
        ["Type": "InternalBattery", "Current Capacity": left, "Max Capacity": 100, "Power Source State": state, "Is Charging": charging]
    }
    @Test func readsWhatMacOSReports() {
        let away = Battery([["Type": "UPS"], source(15, "Battery Power", charging: false)])
        #expect(away.level == 0.15 && !away.isPluggedIn && !away.isCharging)
        let charging = Battery([source(60, "AC Power", charging: true)])
        #expect(charging.level == 0.6 && charging.isPluggedIn && charging.isCharging)
        let held = Battery([source(80, "AC Power", charging: false)])
        #expect(held.isPluggedIn && !held.isCharging)
    }
    @Test func aMacWithoutABatteryIsPluggedIn() {
        let desktop = Battery([])
        #expect(desktop.level == 1 && desktop.isPluggedIn && !desktop.isCharging)
        #expect(Battery([["Type": "InternalBattery", "Current Capacity": 5, "Max Capacity": 0]]) == desktop)
    }
}

@Suite struct TypefaceTests {
    @Test func chicagoWritesOnlyWhatItHasWhole() throws {
        let chicago = try #require(Typeface.chicagoFont)
        for text in ["", "Shuffle Songs", "Add Music…", "Café – Zoë", "✓"] { #expect(Typeface.has(chicago, text), "\(text)") }
        for text in ["Ağ gəmi", "Привет", "音楽", "🎧"] { #expect(!Typeface.has(chicago, text), "\(text)") }
    }
}

@Suite(.serialized) struct BodyColorTests {
    private func brightness(_ colors: [Color]) -> [Double] {
        colors.map { let c = NSColor($0).usingColorSpace(.sRGB)!; return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent }
    }

    @Test func hexReadsRedGreenBlue() {
        let c = NSColor(Color(hex: 0x3DB6E5)).usingColorSpace(.sRGB)!
        #expect([c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) } == [0x3D, 0xB6, 0xE5])
    }
    /// Easy to mix up: the black player's wheel is lighter than its body, the gray one's is darker.
    @Test func theWheelStandsOutTheRightWay() {
        let black = Player.classic.color("black").finish, gray = Player.classic.color("gray").finish
        #expect(brightness(black.wheel).min()! > brightness(black.body).max()!)
        // The bottom edge lies below the wheel.
        #expect(brightness(gray.wheel).max()! < brightness(gray.body.dropLast()).min()!)
    }
    @Test func pickingAColorIsRemembered() throws {
        let keys = ["player", "bodyColor"], saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject)
        let model = PlayerModel()
        #expect(model.color.id == "silver")
        model.open(.settings)
        model.move(to: try #require(model.rows.firstIndex { $0.title == "Color" && $0.detail == "Silver" && $0.opens }))
        model.press(.select)
        #expect(model.rows.map(\.title) == ["Silver", "Black", "Gray"])
        #expect(model.rows.map(\.detail) == ["✓", "", ""])
        model.move(to: 1)
        model.press(.select)
        #expect(model.color.id == "black" && model.rows.map(\.detail) == ["", "✓", ""])
        #expect(PlayerModel().color.id == "black")
        UserDefaults.standard.set("pink", forKey: "bodyColor")
        #expect(PlayerModel().color.id == "silver")
    }
}

@Suite struct SystemTests {
    let now = Date(timeIntervalSince1970: 1_000_000)
    func report(_ json: String) -> NowPlaying? { SystemReport.decode(Data(json.utf8))?.nowPlaying(at: now) }

    @Test func positionCountsFromTheTimestamp() {
        let song = report(#"{"app":"a","playing":true,"title":"T","duration":200,"elapsed":10,"age":30}"#)!
        #expect(abs(song.position(at: now) - 40) < 0.001)
        #expect(song.position(at: now.addingTimeInterval(9999)) == 200)
        let paused = report(#"{"app":"a","playing":false,"title":"T","duration":200,"elapsed":10,"age":30}"#)!
        #expect(paused.position(at: now) == 10)
    }
    @Test func onlyRealChangesCauseRedraws() {
        let song = NowPlaying(title: "T", duration: 200, elapsed: 10, asOf: now, isPlaying: true)
        var later = NowPlaying(title: "T", duration: 200, elapsed: 15.2, asOf: now.addingTimeInterval(5), isPlaying: true)
        #expect(song.matches(later, at: now.addingTimeInterval(5)))
        later.elapsed = 60  // the user skipped ahead
        #expect(!song.matches(later, at: now.addingTimeInterval(5)))
        later = song; later.isPlaying = false
        #expect(!song.matches(later, at: now))
    }
    @Test func badReportsAreHarmless() {
        #expect(report("nonsense") == nil)
        #expect(report("{}") == nil)
        #expect(report(#"{"app":"a","playing":true,"title":""}"#) == nil)
        #expect(report(#"{"app":"a","title":5}"#) == nil)
        let odd = report(#"{"app":"a","title":"x\ny","duration":-5,"elapsed":1e300}"#)!
        #expect(odd.title == "x y" && odd.duration == 0 && odd.elapsed <= 359_999)
        #expect(report("{\"app\":\"a\",\"title\":\"\(String(repeating: "z", count: 5000))\"}")!.title.count == 300)
    }
    @Test func linesSplitAndOversizedInputIsRefused() {
        var buffer = LineBuffer()
        #expect(buffer.append(Data("{\"a\"".utf8)) == [])
        #expect(buffer.append(Data(":1}\n{}\n{".utf8)) == [Data("{\"a\":1}".utf8), Data("{}".utf8)])
        #expect(buffer.append(Data(count: LineBuffer.limit + 1)) == nil)
    }
    @Test func shortInterruptionsAreIgnored() {
        let song = NowPlaying(title: "Song", isPlaying: true, appID: "browser"), other = NowPlaying(title: "Other", appID: "spotify")
        #expect(shouldHold(shown: song, incoming: other, shownFor: 0.5))
        #expect(shouldHold(shown: song, incoming: nil, shownFor: 0.5))
        #expect(!shouldHold(shown: song, incoming: other, shownFor: 2))
        #expect(!shouldHold(shown: song, incoming: NowPlaying(title: "Song", appID: "browser"), shownFor: 0.5))
    }
}

@Suite struct SourceTests {
    func pick(_ choice: SourceChoice = .auto, from current: SourceKind = .system, loaded: Bool = false, files: Bool = false, app: String? = nil, playing: Bool = false) -> SourceKind {
        pickSource(choice: choice, current: current, filesLoaded: loaded, filesPlaying: files, systemApp: app, systemPlaying: playing)
    }
    @Test func autoFollowsWhatPlays() {
        #expect(pick(app: "com.google.Chrome", playing: true) == .system)
        #expect(pick(app: SpotifyApp.bundleID, playing: true) == .spotify)
        #expect(pick(app: AppleMusicApp.bundleID, playing: true) == .appleMusic)
        #expect(pick(loaded: true, files: true, app: SpotifyApp.bundleID, playing: true) == .files)
        #expect(pick(from: .files, loaded: true, app: "com.google.Chrome", playing: true) == .system)
    }
    @Test func pausingDoesNotSwitch() {
        #expect(pick(from: .files, loaded: true, app: SpotifyApp.bundleID) == .files)
        #expect(pick(from: .spotify, loaded: true, app: SpotifyApp.bundleID) == .spotify)
    }
    @Test func aChosenSourceStays() {
        #expect(pick(.files, app: "x", playing: true) == .files)
        #expect(pick(.spotify, loaded: true, files: true) == .spotify)
        #expect(pick(.appleMusic, app: SpotifyApp.bundleID, playing: true) == .appleMusic)
    }
}

@Suite struct QueueTests {
    let songs = (0..<5).map { Track(path: "\($0)", modified: 0, title: "\($0)", artist: "", album: "", number: $0, duration: 1) }

    @Test func endingAndRepeating() {
        var queue = PlayQueue(songs, startAt: 4, shuffle: .off)!
        #expect(!queue.advance(.off, pressed: false) && queue.index == 4)
        let stayed = queue.advance(.one, pressed: false)
        #expect(stayed && queue.index == 4)
        let wrapped = queue.advance(.all, pressed: false)
        #expect(wrapped && queue.index == 0)
        queue.goBack()
        #expect(queue.index == 0)
    }
    @Test func shuffleKeepsTheCurrentSongAndCanBeUndone() {
        var queue = PlayQueue(songs, startAt: 2, shuffle: .songs)!
        #expect(queue.current == songs[2] && Set(queue.tracks) == Set(songs))
        queue.setShuffle(.off)
        #expect(queue.tracks == songs && queue.index == 2)
        #expect(PlayQueue([], startAt: 0, shuffle: .off) == nil)
    }
    @Test func aWholeListStartsAtItsFirstSongUnlessShuffled() {
        func starts(shuffle: ShuffleMode) -> Set<Track> { Set((0..<200).map { _ in PlayQueue(songs, shuffle: shuffle)!.current }) }
        #expect(starts(shuffle: .off) == [songs[0]] && starts(shuffle: .albums) == [songs[0]])
        #expect(starts(shuffle: .songs) == Set(songs))
        #expect(PlayQueue([], shuffle: .songs) == nil)
    }
}

/// Shuffle set to Albums: the current album in order, then the other albums at random, each in order.
@Suite struct AlbumShuffleTests {
    let library: [Track], albums: [Album]
    init() {
        func song(_ album: String, _ n: Int) -> Track { Track(path: "\(album)\(n)", modified: 0, title: "\(9 - n)\(album)", artist: n == 3 ? "Guest" : "Band", album: album, number: n, duration: 1) }
        library = ["A", "B", "C", "D", "E"].flatMap { album in (1...3).map { song(album, $0) } }.sorted { $0.title < $1.title }  // like the list of all songs
        albums = Album.all(in: library)
    }
    func paths(_ queue: PlayQueue) -> [String] { queue.tracks.map(\.path) }
    /// The names of the albums in the order they play, if each plays whole and in order.
    func order(_ queue: PlayQueue) -> [String]? {
        let names = stride(from: 0, to: queue.tracks.count, by: 3).map { queue.tracks[$0].album }
        return paths(queue) == names.flatMap { name in (1...3).map { "\(name)\($0)" } } ? names : nil
    }

    @Test func theCurrentAlbumComesFirstAndTheOthersFollowWhole() throws {
        let start = try #require(library.firstIndex { $0.path == "C2" })
        var orders: Set<[String]> = []
        for _ in 0..<50 {
            let queue = PlayQueue(library, startAt: start, shuffle: .albums, albums: albums)!
            #expect(queue.current.path == "C2" && queue.index == 1)
            let names = try #require(order(queue))
            #expect(names.first == "C" && names.sorted() == ["A", "B", "C", "D", "E"])
            orders.insert(names)
        }
        #expect(orders.count > 1)
    }
    @Test func pickingAnAlbumLeadsOnToTheRestOfTheLibrary() {
        let queue = PlayQueue(albums[1].songs, shuffle: .albums, albums: albums)!
        #expect(queue.current.path == "B1" && order(queue)?.first == "B" && queue.tracks.count == 15)
    }
    @Test func oneArtistsPartOfAnAlbumStaysThatPart() {
        let part = albums[0].songs.filter { $0.artist == "Band" }
        let queue = PlayQueue(part, shuffle: .albums, albums: albums)!
        #expect(paths(queue).prefix(2) == ["A1", "A2"] && !paths(queue).contains("A3") && queue.tracks.count == 14)
    }
    /// By then a song from outside the picked list may be playing. It has to stay the current one.
    @Test func switchingModesInALaterAlbumStaysInThatAlbum() {
        for mode in [ShuffleMode.off, .songs] {
            var queue = PlayQueue(albums[0].songs, shuffle: .albums, albums: albums)!
            for _ in 0..<4 { _ = queue.advance(.off, pressed: true) }
            let now = queue.current
            #expect(now.album != "A" && now.number == 2)
            queue.setShuffle(mode, albums: albums)
            #expect(queue.current == now && Set(queue.tracks.map(\.album)) == [now.album] && queue.tracks.count == 3)
            if mode == .off { #expect(queue.tracks.map(\.number) == [1, 2, 3]) }
        }
    }
    @Test func switchingToAlbumsAndBackKeepsTheList() {
        var queue = PlayQueue(library, startAt: 7, shuffle: .off)!
        let now = queue.current
        queue.setShuffle(.albums, albums: albums); #expect(queue.current == now && order(queue)?.first == now.album)
        queue.setShuffle(.off, albums: albums); #expect(queue.tracks == library && queue.index == 7)
    }
}

@Suite struct ShuffleSettingTests {
    @Test func theOldSwitchBecomesSongs() {
        #expect(ShuffleMode(saved: true) == .songs && ShuffleMode(saved: false) == .off && ShuffleMode(saved: nil) == .off)
        #expect(ShuffleMode(saved: "albums") == .albums && ShuffleMode(saved: "songs") == .songs && ShuffleMode(saved: "nonsense") == .off)
    }
    @Test func theSettingSurvivesAnUpdateAndARestart() {
        let before = UserDefaults.standard.object(forKey: "shuffle")
        defer { UserDefaults.standard.set(before, forKey: "shuffle") }
        UserDefaults.standard.set(true, forKey: "shuffle")  // what earlier versions saved
        let files = LocalPlayer()
        #expect(files.shuffle == .songs)
        files.shuffle = .albums
        #expect(LocalPlayer().shuffle == .albums)
        files.shuffle = .off
        #expect(LocalPlayer().shuffle == .off)
    }
    @Test func settingsOfferAllThree() throws {
        let model = PlayerModel(), before = model.files.shuffle
        defer { model.files.shuffle = before }
        model.files.shuffle = .off
        model.open(.settings)
        model.move(to: try #require(model.rows.firstIndex { $0.title == "Shuffle" }))
        let seen = (0..<4).map { _ in model.press(.select); return model.highlighted!.detail }
        #expect(seen == ["Songs", "Albums", "Off", "Songs"])
    }
    @Test func shuffleSongsStillMeansSongs() {
        let model = PlayerModel(), before = (model.files.shuffle, model.choice)
        defer { (model.files.shuffle, model.choice) = before }
        model.library.show([Track(path: "/a", modified: 0, title: "Compass", artist: "", album: "", number: 0, duration: 1)])
        #expect(model.files.albums() == model.library.albums)
        model.files.shuffle = .albums
        model.rows.first { $0.title == "Shuffle Songs" }!.action()
        #expect(model.files.shuffle == .songs)
    }
}

/// When a change of output pauses the music: only when the headphones in use are gone.
@Suite struct HeadphoneTests {
    typealias Output = HeadphoneWatch.Output
    let speakers = Output(device: 1, isHeadphones: false), headphones = Output(device: 2, isHeadphones: true), monitor = Output(device: 3, isHeadphones: false)

    /// Whether each change pauses. The first is only what the app finds when it opens.
    func pauses(_ changes: (now: Output?, connected: Set<UInt32>, at: Double)...) -> [Bool] {
        var watch = HeadphoneWatch()
        return changes.map { watch.areGone(now: $0.now, connected: $0.connected, at: $0.at) }
    }

    @Test func unpluggingOrDisconnectingPauses() {
        #expect(pauses((headphones, [1, 2], 0), (speakers, [1], 9)) == [false, true])
    }
    /// macOS reports the lost device and the new output one after the other. Either may come first.
    @Test func bothOrdersOfReportsPause() {
        #expect(pauses((headphones, [1, 2], 0), (headphones, [1], 9)) == [false, true])
        #expect(pauses((headphones, [1, 2], 0), (speakers, [1, 2], 9), (speakers, [1], 9.2), (speakers, [1], 9.3)) == [false, false, true, false])
    }
    /// They have one device for both, and only its source changes.
    @Test func olderMacsKeepTheSameDevice() {
        let jack = Output(device: 1, isHeadphones: true)
        #expect(pauses((jack, [1], 0), (speakers, [1], 9), (jack, [1], 20)) == [false, true, false])
    }
    @Test func pluggingInDoesNotPause() {
        #expect(pauses((speakers, [1], 0), (speakers, [1, 2], 9), (headphones, [1, 2], 9.1)) == [false, false, false])
    }
    @Test func choosingAnotherOutputDoesNotPause() {
        // The headphones are unplugged only later, when nothing plays through them any more.
        #expect(pauses((headphones, [1, 2, 3], 0), (speakers, [1, 2, 3], 9), (monitor, [1, 2, 3], 20), (monitor, [1, 3], 30)) == [false, false, false, false])
    }
    /// An AirPlay speaker leaves the list as soon as something else is chosen.
    @Test func losingAnythingElseDoesNotPause() {
        #expect(pauses((monitor, [1, 2, 3], 0), (speakers, [1, 2], 9), (speakers, [1], 9.1)) == [false, false, false])
    }
    @Test func aMacWithoutAnyOutputCopes() {
        #expect(pauses((headphones, [2], 0), (nil, [], 9), (headphones, [2], 20)) == [false, true, false])
    }
}

@Suite struct SpotifySecurityTests {
    @Test func pkceMatchesRFC7636() {
        #expect(PKCE(verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk").challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(PKCE().verifier.count == 43 && PKCE().verifier != PKCE().verifier)
    }
    @Test func onlySpotifyIsReachable() {
        for good in ["https://api.spotify.com/v1/me", "https://i.scdn.co/image/x"] { #expect(SpotifyHTTP.isAllowed(URL(string: good)!)) }
        for bad in ["http://api.spotify.com/", "https://api.spotify.com.evil.com/", "https://evilscdn.co/", "https://u@api.spotify.com/", "https://api.spotify.com:8443/", "file:///etc/passwd"] {
            #expect(!SpotifyHTTP.isAllowed(URL(string: bad)!), "\(bad)")
        }
    }
    @Test func onlyPlainIDsReachSpotify() {
        #expect(SpotifyApp.isSafe(uri: "spotify:track:4uLU6hMCjMI75M1A2tKUQC"))
        for bad in ["spotify:track:4uLU6hMCjMI75M1A2tKUQC\" & quit & \"", "spotify:track:", "spotify:track:4uLU6hMCjMI75M1A2tKUQC\n", "https://open.spotify.com"] { #expect(!SpotifyApp.isSafe(uri: bad)) }
    }
    @Test func loginReplyMustMatch() throws {
        #expect(try SpotifyLibrary.code(from: URL(string: "x://callback?code=abc&state=s")!, expecting: "s") == "abc")
        #expect(throws: (any Error).self) { try SpotifyLibrary.code(from: URL(string: "x://callback?code=abc&state=other")!, expecting: "s") }
        #expect(throws: (any Error).self) { try SpotifyLibrary.code(from: URL(string: "x://callback?error=access_denied&state=s")!, expecting: "s") }
    }
    @Test func readsBothSongShapes() throws {
        let json = #"{"items":[{"item":{"name":"A","uri":"u","artists":[{"name":"X"}]}},{"track":{"name":"B","uri":"v"}},null,{"track":true}],"next":null}"#
        let page = try JSONDecoder().decode(SpotifyLibrary.Page<SpotifyLibrary.SongItem>.self, from: Data(json.utf8))
        #expect(page.items?.map { $0?.details?.name } == ["A", "B", nil, nil])
    }
}

@Suite struct AppleMusicTests {
    let a = "00000000000000AA", b = "00000000000000BB"

    @Test func onlyPersistentIDsAreUsed() {
        #expect(AppleMusicApp.isSafe(id: "0123456789ABCDEF"))
        for bad in ["", "0123456789ABCDE", "0123456789ABCDEF0", "0123456789ABCDEF\n", "0123456789ABCDE\"", "0123456789ABCDEG"] { #expect(!AppleMusicApp.isSafe(id: bad), "\(bad)") }
    }
    @Test func songsStayMatched() {
        #expect(AppleMusicApp.songs(ids: [a, "bad", b], names: ["One", "Two", "Three"], artists: ["X", "Y", ""])
            == [.init(id: a, name: "One", artist: "X"), .init(id: b, name: "Three", artist: "")])
        #expect(AppleMusicApp.songs(ids: [], names: [], artists: []) == [])
        #expect(AppleMusicApp.songs(ids: [a, b], names: ["One"], artists: ["X", "Y"]) == nil)
    }
    @Test func builtInListsAreLeftOut() {
        let c = "00000000000000CC", kinds = ["kSpL", "kNon", "kSpF", "kSpZ"].map { AppEvents.code($0) }
        #expect(AppleMusicApp.playlists(ids: ["0000000000000005", a, b, c], names: ["Library", "Road Trip", "Folder", "Music"], kinds: kinds)
            == [.init(id: c, name: "All Songs"), .init(id: a, name: "Road Trip")])
        #expect(AppleMusicApp.playlists(ids: [a], names: ["One"], kinds: []) == nil)
    }
    @Test func aPickedSongLeadsToItsNeighbours() {
        let run = AppleMusicApp.Run(playlist: "p", songs: [a, b], index: 0)
        #expect(run.step(1, from: .appleMusic(a))?.index == 1)
        #expect(run.step(-1, from: .appleMusic(a)) == nil && run.step(1, from: .appleMusic(a))?.step(1, from: .appleMusic(b)) == nil)
        #expect(run.step(1, from: .appleMusic(b)) == nil && run.step(1, from: nil) == nil)  // the user chose something in Music
    }
    @Test func closedAppIsNeverAsked() async {
        let music = AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app")
        await music.loadPlaylists()
        await music.open("0123456789ABCDEF")
        #expect(music.playlists.isEmpty && music.songs.isEmpty && !music.isLoading)
    }
}

@Suite struct PermissionTests {
    @Test func aSilentAppIsToldApartFromARefusal() {
        #expect(AppEvents.Failure(code: -1712) == .noAnswer)
        #expect(AppEvents.Failure(code: -1743) == .denied)
        #expect(AppEvents.Failure(code: -1728) == .failed)
    }
    @Test func theLatestTroubleCounts() {
        let app = SpotifyApp()
        app.note(AppEvents.Failure.noAnswer); #expect(app.trouble == .noAnswer)
        app.note(AppEvents.Failure.denied); #expect(app.isDenied)
        app.note(AppEvents.Failure.failed); #expect(app.isDenied)  // says nothing about permission
        app.note(AppEvents.Failure.noAnswer); #expect(app.trouble == .noAnswer)
    }
    /// macOS keeps the app from answering for as long as its permission question is open.
    @Test func aWaitingQuestionIsMentioned() {
        #expect(PlayerModel.reason("Spotify", .noAnswer, isRunning: true) == "Spotify isn't answering. If macOS asks, allow Jogwheel to control it.")
        #expect(PlayerModel.reason("Spotify", nil, isRunning: true) == "Play something in Spotify.")
        #expect(PlayerModel.reason("Spotify", .noAnswer, isRunning: false) == "Open Spotify and play something.")
        #expect(PlayerModel.reason("Spotify", .denied, isRunning: true).hasPrefix("Allow Jogwheel to control Spotify in System Settings"))
    }
}

/// Answers for Spotify without the network. Each reply waits until the test sends it.
final class FakeSpotify {
    private var waiting: [(url: String, done: CheckedContinuation<(Int, String), Never>)] = []

    func model(music: AppleMusicApp = AppleMusicApp(bundleID: "io.github.haciyevaga.not-an-app")) -> PlayerModel {
        PlayerModel(music: music, account: SpotifyLibrary(access: ("token", .distantFuture)) { [self] in await answer($0) },
                    onTheGo: OnTheGo(file: FileManager.default.temporaryDirectory.appending(path: "jogwheel-\(UUID()).json")))
    }
    private func answer(_ request: URLRequest) async -> (Data, HTTPURLResponse) {
        let url = request.url!
        let (status, json) = await withCheckedContinuation { waiting.append((url.absoluteString, $0)) }
        return (Data(json.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
    /// Starts something, and returns once its request is waiting for a reply.
    func start(_ work: @escaping () async -> Void) async -> Task<Void, Never> {
        let before = waiting.count, task = Task { await work() }
        while waiting.count == before { await Task.yield() }
        return task
    }
    func reply(to part: String, _ status: Int, _ json: String = "{}") {
        let i = waiting.firstIndex { $0.url.contains(part) }!
        waiting.remove(at: i).done.resume(returning: (status, json))
    }
    static let song = #"{"items":[{"item":{"name":"Compass","uri":"spotify:track:4uLU6hMCjMI75M1A2tKUQC"}}],"next":null}"#
    static let playlists = #"{"items":[{"id":"party","name":"Party","uri":"spotify:playlist:4uLU6hMCjMI75M1A2tKUQC"}],"next":null}"#
    static func screen(_ id: String) -> Screen { .playlist(id: id, name: id, uri: "spotify:playlist:4uLU6hMCjMI75M1A2tKUQC") }
}

@Suite(.timeLimit(.minutes(1))) struct SpotifyListTests {
    let spotify = FakeSpotify()

    @Test func anErrorStaysWithItsOwnPlaylist() async {
        let model = spotify.model()
        let first = await spotify.start { await model.account.open(.playlist("first")) }
        model.open(FakeSpotify.screen("second"))
        let second = await spotify.start { await model.account.open(.playlist("second")) }
        spotify.reply(to: "first", 403); await first.value
        #expect(model.note == "Loading…")
        spotify.reply(to: "second", 200, FakeSpotify.song); await second.value
        #expect(model.note == nil && model.rows.map(\.title) == ["Play All", "Compass"])
    }
    @Test func aPlaylistsErrorStaysOutOfTheListOfPlaylists() async {
        let model = spotify.model()
        model.open(.spotify); model.open(FakeSpotify.screen("first"))
        let first = await spotify.start { await model.account.open(.playlist("first")) }
        spotify.reply(to: "first", 403); await first.value
        #expect(model.note == "Spotify won't share this list.")
        model.press(.menu)
        #expect(model.path.screen == .spotify && model.note == nil)
    }
    @Test func openingAPlaylistTwiceShowsItsSongsOnce() async {
        let model = spotify.model()
        let one = await spotify.start { await model.account.open(.playlist("first")) }
        let two = await spotify.start { await model.account.open(.playlist("first")) }
        spotify.reply(to: "first", 200, FakeSpotify.song); await one.value
        spotify.reply(to: "first", 200, FakeSpotify.song); await two.value
        #expect(model.account.songs.count == 1)
    }
}

/// Real folders and bookmarks. Deleting a folder stands in for unplugging its drive.
@Suite(.serialized) struct MusicFolderTests {
    @Test(.timeLimit(.minutes(1))) func anUnpluggedFolderSurvivesAddingAnother() async throws {
        let box = URL(filePath: "/private/tmp").appending(path: "jogwheel-\(UUID())"), drive = box.appending(path: "Drive"), other = box.appending(path: "Other")
        func plugIn(_ folder: URL) throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        func start() -> MusicLibrary { MusicLibrary(cache: box.appending(path: "library.json")) }
        func names(_ library: MusicLibrary) -> [String] { library.folders.map(\.lastPathComponent).sorted() }
        let before = UserDefaults.standard.object(forKey: "folders")
        defer { UserDefaults.standard.set(before, forKey: "folders"); try? FileManager.default.removeItem(at: box) }
        UserDefaults.standard.removeObject(forKey: "folders")
        try plugIn(drive); try plugIn(other)
        start().add([drive])

        try FileManager.default.removeItem(at: drive)
        let without = start()
        #expect(without.restore() == 1 && without.folders.isEmpty)
        without.add([other])
        try plugIn(drive)
        let back = start()
        #expect(back.restore() == 0 && names(back) == ["Drive", "Other"])

        // Added again by hand, it counts once, and nothing is missing at the next start.
        try FileManager.default.removeItem(at: drive)
        let again = start()
        #expect(again.restore() == 1)
        try plugIn(drive)
        again.add([drive])
        let last = start()
        #expect(last.restore() == 0 && names(last) == ["Drive", "Other"])

        // Forgetting covers the missing ones too.
        try FileManager.default.removeItem(at: drive)
        let forgetful = start()
        #expect(forgetful.restore() == 1)
        forgetful.removeAll()
        #expect(start().restore() == 0)

        // The drive can also go while the app is open.
        try plugIn(drive)
        let open = start()
        open.add([drive])
        try FileManager.default.removeItem(at: drive)
        open.add([other])
        try plugIn(drive)
        let end = start()
        #expect(end.restore() == 0 && names(end) == ["Drive", "Other"])
        while open.isScanning || end.isScanning { try await Task.sleep(for: .milliseconds(10)) }
    }
}
