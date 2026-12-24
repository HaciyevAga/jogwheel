// Draws Resources/AppIcon.icns, and the picture at the top of the README if cwebp is installed. Run: swift scripts/icon.swift
import AppKit
import SwiftUI

func color(_ hex: UInt32) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}
func vertical(_ colors: Color...) -> LinearGradient { LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom) }

/// Fine specks, like the metal of the player. They also keep the soft shading from showing steps.
let grain: Image = {
    let side = 1024
    var seed: UInt32 = 1
    func random() -> Double { seed = seed &* 1_664_525 &+ 1_013_904_223; return Double(seed >> 8) / Double(1 << 24) }
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    for i in 0..<side * side {
        let speck = (random() + random() + random() - 1.5) / 1.5
        let strength = UInt8(abs(speck) * (speck > 0 ? 70 : 20))  // on light metal, white needs more to show
        pixels[i * 4 + 3] = strength
        if speck > 0 { for c in 0..<3 { pixels[i * 4 + c] = strength } }
    }
    let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(pixels) as CFData)!,
                        decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    return Image(decorative: image, scale: 1)
}()

/// A thick line along a circle, with round ends. Angles are clockwise from the right.
struct Arc: Shape {
    let from: Double, to: Double, width: CGFloat
    func path(in rect: CGRect) -> Path {
        Path { $0.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: rect.width / 2, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false) }
            .strokedPath(StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

/// The wheel of the silver player, with the trail of a thumb that turns it.
struct Icon: View {
    /// For 16 and 32 pixels: a thicker trail, and no thumb.
    let small: Bool

    var body: some View {
        ZStack {
            metal
            wheel
            trail
            button
        }
        .frame(width: 1024, height: 1024)
    }

    var metal: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        return shape.fill(vertical(color(0xF4F6F7), color(0xDDE2E5), color(0xB4BBC0)))
            .overlay { RadialGradient(colors: [.white.opacity(0.9), .white.opacity(0)], center: UnitPoint(x: 0.15, y: 0), startRadius: 0, endRadius: 680) }
            .overlay { grain }
            // A polished edge: bright where it faces the light, and a dark line where it turns down to the face.
            .overlay { shape.inset(by: 7).stroke(vertical(.black.opacity(0.07), .black.opacity(0.16)), lineWidth: 3).blur(radius: 1) }
            .overlay { shape.strokeBorder(vertical(.white, .white.opacity(0.55), color(0x8E969C)), lineWidth: 7) }
            .clipShape(shape)
            .frame(width: 824, height: 824)
            .shadow(color: .black.opacity(0.12), radius: 3, y: 2).shadow(color: .black.opacity(0.26), radius: 14, y: 10)
    }

    var wheel: some View {
        ZStack {
            // The gap around the wheel: dark above, and a lip that catches the light below.
            Circle().fill(vertical(color(0x7F868C), color(0xB9BFC3), .white)).frame(width: 676, height: 676)
            Circle().fill(vertical(.white, color(0xFAFBFC), color(0xE9EDF0)).shadow(.inner(color: .black.opacity(0.20), radius: 9, y: 7)).shadow(.inner(color: .white, radius: 3, y: -4)))
                .frame(width: 662, height: 662)
        }
    }

    var trail: some View {
        let from = 170.0, to = 314.0, across: CGFloat = 452, width: CGFloat = small ? 130 : 96
        // Both gradients start at 134 degrees, far from the trail, because they jump back there.
        func around(_ stops: [Gradient.Stop]) -> AngularGradient { AngularGradient(stops: stops, center: .center, angle: .degrees(134)) }
        let blue = around([.init(color: color(0x74D8FB), location: 0.1), .init(color: color(0x22ABE6), location: 0.32), .init(color: color(0x0377C2), location: 0.47)])
        let fade = around([.init(color: .black.opacity(0), location: small ? 0 : 0.1), .init(color: .black, location: small ? 0.12 : 0.30)])
        let shine = around([.init(color: .white.opacity(0.6), location: 0.36), .init(color: .white.opacity(0), location: 0.47)])
        let arc = Arc(from: from, to: to, width: width)
        return ZStack {
            arc.fill(blue).blur(radius: 16).opacity(0.38).offset(y: 9)  // its light on the wheel
            arc.fill(blue.shadow(.inner(color: color(0x003C74).opacity(0.55), radius: 7, y: 5)).shadow(.inner(color: .white.opacity(0.55), radius: 2, y: -3)))
            if !small {
                Arc(from: from, to: to, width: 5).fill(shine).padding(-28).blur(radius: 2.5)  // a reflection near the outer edge
                thumb.offset(x: across / 2 * cos(to * .pi / 180), y: across / 2 * sin(to * .pi / 180))
            }
        }
        .frame(width: across, height: across)
        .padding(150).mask { fade }
    }

    var thumb: some View {
        Circle().fill(RadialGradient(colors: [.white, color(0xF3F7FA), color(0xC9D6DF)], center: UnitPoint(x: 0.38, y: 0.26), startRadius: 0, endRadius: 46))
            .overlay { Circle().strokeBorder(vertical(.white, .white.opacity(0.2)), lineWidth: 2) }
            .frame(width: 60, height: 60)
            .shadow(color: color(0x002B55).opacity(0.55), radius: 7, y: 6)
    }

    /// Hollow, so its shade is above and its light below.
    var button: some View {
        ZStack {
            Circle().fill(vertical(color(0x9AA1A6), color(0xD5DADD), .white)).frame(width: 254, height: 254)
            Circle().fill(vertical(color(0xB3BABF), color(0xD0D6D9), color(0xEEF1F3)).shadow(.inner(color: .black.opacity(0.32), radius: 13, y: 9)))
                .overlay { grain }
                .overlay { Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: UnitPoint(x: 0.5, y: 0.92), startRadius: 0, endRadius: 130)) }
                .frame(width: 242, height: 242).clipShape(Circle())
        }
    }
}

@MainActor func draw(_ pixels: Int, to file: URL) throws {
    let renderer = ImageRenderer(content: Icon(small: pixels <= 32))
    renderer.scale = CGFloat(pixels) / 1024
    try NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!.write(to: file)
}

func run(_ tool: String, _ arguments: String...) throws -> Int32 {
    let process = try Process.run(URL(fileURLWithPath: "/usr/bin/env"), arguments: [tool] + arguments)
    process.waitUntilExit()
    return process.terminationStatus
}

MainActor.assumeIsolated {
    do {
        let set = FileManager.default.temporaryDirectory.appending(path: "Jogwheel-\(UUID().uuidString).iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] { try draw(size * scale, to: set.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png")) }
        }
        let status = try run("iconutil", "-c", "icns", set.path, "-o", "Resources/AppIcon.icns")
        if try run("cwebp", "-quiet", "-q", "90", set.appending(path: "icon_256x256.png").path, "-o", "docs/images/icon.webp") != 0 { print("docs/images/icon.webp is unchanged: cwebp failed") }
        try FileManager.default.removeItem(at: set)
        exit(status)
    } catch { fatalError("\(error)") }
}
