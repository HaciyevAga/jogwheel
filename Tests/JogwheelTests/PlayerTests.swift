import AppKit
import SwiftUI
import Testing
@testable import Jogwheel

extension Player {
    /// Not in Settings. Wider and shorter than the classic, with colors of its own.
    static let test = Player(id: "test", title: "Test", size: CGSize(width: 291, height: 392),
                             colors: ["pink", "black"].map { BodyColor(id: $0, finish: classic.colors[0].finish) }) { _ in AnyView(Color.pink) }
}

@Suite(.serialized) struct PlayerTests {
    /// Starts without saved players and colors, and puts them back.
    private func fresh(_ test: () async throws -> Void) async rethrows {
        let keys = ["player", "bodyColor"], before = keys.map { UserDefaults.standard.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { UserDefaults.standard.set(value, forKey: key) } }
        keys.forEach(UserDefaults.standard.removeObject)
        try await test()
    }

    @Test func theClassicIsTheDefault() async {
        await fresh {
            #expect(PlayerModel().player.id == "classic")
            UserDefaults.standard.set("one from a later version", forKey: "player")
            #expect(PlayerModel().player.id == "classic")
        }
    }

    @Test func settingsListsEveryPlayer() async throws {
        try await fresh {
            let model = PlayerModel()
            model.open(.settings)
            model.move(to: try #require(model.rows.firstIndex { $0.title == "Player" && $0.detail == "Classic" && $0.opens }))
            model.press(.select)
            #expect(model.rows.map(\.title) == Player.all.map(\.title) && model.rows.map(\.detail) == Player.all.map { $0.id == "classic" ? "✓" : "" })
            for i in Player.all.indices.reversed() {
                model.move(to: i); model.press(.select)
                #expect(model.player.id == Player.all[i].id && PlayerModel().player.id == Player.all[i].id && model.rows[i].detail == "✓")
            }
        }
    }

    @Test func everyPlayerRemembersItsColor() async throws {
        await fresh {
            let model = PlayerModel()
            model.color = Player.classic.color("gray")
            model.player = .test
            #expect(model.color.id == "pink")
            model.color = Player.test.color("black")
            model.player = .classic
            #expect(model.color.id == "gray" && PlayerModel().color.id == "gray")
            model.player = .test
            #expect(model.color.id == "black")
        }
    }

    /// Up to 0.5 only the classic's color was saved, as a string.
    @Test func updatingKeepsTheColor() async throws {
        await fresh {
            UserDefaults.standard.set("black", forKey: "bodyColor")
            let model = PlayerModel()
            #expect(model.player.id == "classic" && model.color.id == "black")
            model.player = .test
            #expect(model.color.id == "pink")  // it was the classic that was black
        }
    }

    @Test func idsAndColorsAreClear() {
        #expect(Set(Player.all.map(\.id)).count == Player.all.count && Set(Player.all.map(\.title)).count == Player.all.count)
        for player in Player.all { #expect(!player.colors.isEmpty && Set(player.colors.map(\.id)).count == player.colors.count, "\(player.id)") }
    }

    @Test func aNewSizeStaysPutButOnTheDisplay() {
        let display = CGRect(x: 100, y: 50, width: 1000, height: 800), size = CGSize(width: 291, height: 392)
        func placed(_ x: Double, _ y: Double) -> CGRect { DevicePanel.frame(for: size, replacing: CGRect(x: x, y: y, width: 275, height: 464), in: display) }
        // The middle of the top edge stays.
        #expect(placed(500, 200) == CGRect(x: 492, y: 272, width: 291, height: 392))
        #expect(DevicePanel.frame(for: CGSize(width: 275, height: 464), replacing: placed(500, 200), in: display).origin == CGPoint(x: 500, y: 200))
        for (x, y) in [(100, 50), (825, 386), (-100, -300), (1050, 800)] as [(Double, Double)] { #expect(display.contains(placed(x, y)), "\(x), \(y)") }
        // A larger player at the bottom moves up.
        #expect(DevicePanel.frame(for: CGSize(width: 275, height: 464), replacing: CGRect(x: 500, y: 50, width: 291, height: 392), in: display).minY == 50)
    }

    @Test func theWindowFollowsThePlayer() async throws {
        try await fresh {
            let model = PlayerModel(), panel = DevicePanel(model: model), display = try #require(NSScreen.main).visibleFrame
            #expect(panel.frame.size == Player.classic.size)
            panel.setFrameOrigin(NSPoint(x: display.midX, y: display.midY - 200))
            let before = panel.frame
            for player in [Player.test, .classic] + Player.all {
                model.player = player
                try await Task.sleep(for: .milliseconds(100))  // SwiftUI lays out the new body later, and mustn't move the window
                #expect(panel.frame.size == player.size && panel.frame.midX == before.midX && panel.frame.maxY == before.maxY, "\(player.id): \(panel.frame)")
            }
            model.player = .classic
            panel.setFrameOrigin(NSPoint(x: display.maxX - 275, y: display.minY))
            model.player = .test
            #expect(display.contains(panel.frame))
        }
    }

    private func input(in view: NSView) -> WheelInput.InputView? {
        if let wheel = view as? WheelInput.InputView { return wheel }
        return view.subviews.compactMap(input).first
    }

    /// Its centre button is almost half the wheel; the classic's is about a third.
    @Test func theShortHasALargerButton() async throws {
        try await fresh {
            for (player, button) in [(Player.classic, WheelButton.next), (.short, .select)] {
                let model = PlayerModel()
                model.player = player
                let panel = DevicePanel(model: model)
                try await Task.sleep(for: .milliseconds(100))
                let wheel = try #require(input(in: panel.contentView!))
                #expect(WheelGeometry.button(x: 0.45, y: 0, radius: 1, hub: wheel.hub) == button, "\(player.id)")
            }
        }
    }

    @Test func holdNamesItsEdge() async {
        await fresh {
            let model = PlayerModel()
            for (player, edge) in [(Player.classic, "top edge"), (.short, "bottom edge")] {
                model.player = player
                model.isLocked = true
                model.press(.select)
                #expect(model.message?.contains(edge) == true, "\(player.id)")
            }
        }
    }

    /// The black one's wheel is darker than its body. The others have a white wheel around a button like the body.
    @Test func theShortComesInSixColors() {
        #expect(Player.short.colors.map(\.title) == ["Silver", "Black", "Blue", "Green", "Pink", "Red"])
        func light(_ color: Color) -> Double { let c = NSColor(color).usingColorSpace(.sRGB)!; return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent }
        for color in Player.short.colors {
            let body = color.finish.body.map(light), wheel = color.finish.wheel.map(light)
            #expect(color.id == "black" ? wheel.max()! < body.min()! : wheel.min()! > body.max()!, "\(color.id)")
        }
    }

    private func picture(_ player: Player, _ screen: Screen) async throws -> NSBitmapImageRep {
        let model = PlayerModel()
        model.player = player
        model.path.open(screen)
        let panel = DevicePanel(model: model), view = panel.contentView!
        try await Task.sleep(for: .milliseconds(200))
        let picture = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: picture)
        return picture
    }

    private func color(_ picture: NSBitmapImageRep, _ x: Double, _ y: Double) -> NSColor {
        let scale = Double(picture.pixelsWide) / picture.size.width
        return picture.colorAt(x: Int(x * scale), y: Int(y * scale))!.usingColorSpace(.sRGB)!
    }

    /// The short's highlight is a deeper blue, and "Now Playing" stands in the middle of the title bar.
    @Test func screensLookLikeTheirPlayer() async throws {
        try await fresh {
            // Where the screen starts, and the title bar and the first row in it.
            for (player, x, y, isDeeper) in [(Player.classic, 24.5, 30.0, false), (.short, 32.5, 26.0, true)] {
                let highlight = color(try await picture(player, .settings), x + 120, y + 25)
                #expect((highlight.redComponent > 0.12) == isDeeper, "\(player.id): \(highlight)")
                let playing = try await picture(player, .nowPlaying)
                let onTheLeft = stride(from: 5.0, to: 50, by: 0.5).contains { color(playing, x + $0, y + 8).brightnessComponent < 0.3 }
                #expect(onTheLeft != isDeeper, "\(player.id)")
            }
        }
    }
}
