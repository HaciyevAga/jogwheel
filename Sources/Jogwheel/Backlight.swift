import Observation
import SwiftUI

/// The light behind the player's screen. The Mac's own display stays as it is.
@Observable final class Backlight {
    /// 0...100
    var brightness = UserDefaults.standard.object(forKey: "brightness") as? Int ?? 100 {
        didSet { UserDefaults.standard.set(brightness, forKey: "brightness") }
    }

    /// Seconds without a touch until the screen goes dark. The original starts with 10; a player that stays in view on a Mac starts with Always On, 0 here.
    var time = UserDefaults.standard.integer(forKey: "backlight") {
        didSet { UserDefaults.standard.set(time, forKey: "backlight"); light() }
    }
    static let times = [5, 10, 15, 20, 30, 60, 0]
    static func title(_ time: Int) -> String { time == 0 ? "Always On" : time == 60 ? "1 Minute" : "\(time) Seconds" }

    private(set) var isLit = true
    /// Videos and slideshows keep it lit.
    @ObservationIgnored var isNeeded: () -> Bool = { false }
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private let second: Duration

    /// Tests have shorter seconds.
    init(second: Duration = .seconds(1)) { self.second = second }

    /// Every button and the wheel light the screen, and start the timer again.
    func light() {
        if !isLit { isLit = true }
        timer?.cancel()
        guard time > 0 else { return }
        timer = Task {
            repeat {
                try? await Task.sleep(for: second * time)
                if Task.isCancelled { return }
            } while isNeeded()
            isLit = false
        }
    }

    /// Switched off, the screen is black until a button is pressed.
    private(set) var isOff = false

    func switchOff() { isOff = true }

    /// True if it was off. The button that switches it on does nothing else.
    func wakes() -> Bool {
        guard isOff else { return false }
        isOff = false
        light()
        return true
    }

    /// How much black lies over the screen. The lowest brightness can still be read, and even the dark screen shows a trace of itself.
    var shade: Double { isOff ? 1 : isLit ? 0.7 * (1 - Double(brightness) / 100) : 0.9 }

    /// The wheel. Says whether anything changed.
    func turn(_ steps: Int) -> Bool {
        let before = brightness
        brightness = max(0, min(100, before + steps * 5))
        return brightness != before
    }
}

extension PlayerModel {
    func switchOff() {
        pausePlaying()
        // Nothing should listen from behind a black screen.
        if extras.memos.state != .idle {
            extras.memos.save()
            if path.screen == .extra(.recording) { back(to: .extra(.voiceMemos)) }
        }
        stopFilming()
        backlight.switchOff()
        AccessibilityNotification.Announcement("Switched off. Press any button to go on.").post()
    }
}

/// Lies over the whole screen, except for messages.
struct ScreenShade: View {
    let model: PlayerModel

    var body: some View {
        Color.black.opacity(model.backlight.shade)
            .animation(.easeOut(duration: model.backlight.isLit ? 0.1 : 0.5), value: model.backlight.isLit)
            // Switched off, a click on the screen only wakes it.
            .onTapGesture { model.press(.select) }.allowsHitTesting(model.backlight.isOff)
    }
}

struct BrightnessView: View {
    let model: PlayerModel

    var body: some View {
        BrightnessBar(brightness: model.backlight.brightness).foregroundStyle(ScreenColor.quietText)
            .padding(.horizontal, 12).frame(maxHeight: .infinity)
    }
}

/// Also shown over videos and slideshows.
struct BrightnessBar: View {
    let brightness: Int

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sun.min.fill").font(.system(size: 11))
            GlassBar(share: Double(brightness) / 100)
            Image(systemName: "sun.max.fill").font(.system(size: 14))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Brightness").accessibilityValue("\(brightness) percent")
    }
}

/// Glass over blue, like the bars of Now Playing.
struct GlassBar: View {
    @Environment(\.screenStyle) private var style
    let share: Double
    /// The diamond means the wheel is moving through the video.
    var marker = false
    /// The triangle marks the volume limit.
    var limit = 1.0

    var body: some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .leading) {
                glass(ScreenColor.bar).border(ScreenColor.barLine, width: 0.5)
                glass(style.barFill).frame(width: filled)
                if marker {
                    Rectangle().fill(.white).stroke(style.highlight[2], lineWidth: 1.5).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45)).offset(x: filled - 4)
                }
                if limit < 1 { Image(systemName: "arrowtriangle.down.fill").font(.system(size: 6)).frame(width: 8).offset(x: g.size.width * limit - 4, y: -7.5) }
            }
        }
        .frame(height: 9)
    }
}
