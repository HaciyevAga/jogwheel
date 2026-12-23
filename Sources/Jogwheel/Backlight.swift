import Observation
import SwiftUI

/// The light behind the player's screen. The Mac's own display stays as it is.
@Observable final class Backlight {
    /// 0...100
    var brightness = UserDefaults.standard.object(forKey: "brightness") as? Int ?? 100 {
        didSet { UserDefaults.standard.set(brightness, forKey: "brightness") }
    }

    /// How much black lies over the screen. The lowest brightness can still be read.
    var shade: Double { 0.8 * (1 - Double(brightness) / 100) }

    /// The wheel. Says whether anything changed.
    func turn(_ steps: Int) -> Bool {
        let before = brightness
        brightness = max(0, min(100, before + steps * 5))
        return brightness != before
    }
}

/// Lies over the whole screen, except for messages.
struct ScreenShade: View {
    let model: PlayerModel

    var body: some View { Color.black.opacity(model.backlight.shade).allowsHitTesting(false) }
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
    let share: Double
    /// The diamond means the wheel is moving through the video.
    var marker = false

    var body: some View {
        GeometryReader { g in
            let filled = g.size.width * max(0, min(1, share))
            ZStack(alignment: .leading) {
                glass(ScreenColor.bar).border(ScreenColor.barLine, width: 0.5)
                glass(ScreenColor.barFill).frame(width: filled)
                if marker {
                    Rectangle().fill(.white).stroke(ScreenColor.highlight[2], lineWidth: 1.5).frame(width: 8, height: 8)
                        .rotationEffect(.degrees(45)).offset(x: filled - 4)
                }
            }
        }
        .frame(height: 9)
    }
}
