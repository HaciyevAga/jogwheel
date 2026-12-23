// Draws Resources/AppIcon.icns, and the picture at the top of the README if cwebp is installed. Run: swift scripts/icon.swift
import AppKit
import SwiftUI

func shade(_ hexes: UInt32...) -> LinearGradient { LinearGradient(colors: hexes.map(color), startPoint: .top, endPoint: .bottom) }
func light(_ top: Color, _ bottom: Color) -> LinearGradient { LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom) }
func color(_ hex: UInt32) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
}

struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines([rect.origin, CGPoint(x: rect.maxX, y: rect.midY), CGPoint(x: rect.minX, y: rect.maxY)])
            path.closeSubpath()
        }
    }
}

/// The wheel of the player, in the blue of its highlighted row, with the trail of a thumb that turns it.
struct Icon: View {
    /// For 16 and 32 pixels, where the trail and the play sign would blur into the button.
    let small: Bool

    var body: some View {
        let body = RoundedRectangle(cornerRadius: 185, style: .continuous)
        let wheel: CGFloat = small ? 690 : 664, button: CGFloat = small ? 290 : 266
        ZStack {
            body.fill(shade(0x55CCF8, 0x0E9DD5, 0x0272B4))
                .overlay { body.strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.05), .black.opacity(0.18)], startPoint: .top, endPoint: .bottom), lineWidth: 5) }
                .frame(width: 824, height: 824).shadow(color: .black.opacity(0.28), radius: 12, y: 10)
            Circle().fill(light(.black.opacity(0.25), .white.opacity(0.9))).frame(width: wheel + 12, height: wheel + 12)
            Circle().fill(shade(0xFFFFFF, 0xF1F4F6))
                .overlay { Circle().strokeBorder(light(.black.opacity(0.3), .black.opacity(0.04)), lineWidth: 5) }
                .frame(width: wheel, height: wheel).shadow(color: .black.opacity(0.16), radius: 20, y: 13)
            if !small { trail }
            Circle().fill(shade(0x0E9DD5, 0x0380C2))
                .overlay { Circle().strokeBorder(light(.black.opacity(0.28), .white.opacity(0.8)), lineWidth: 6) }
                .frame(width: button, height: button)
            if !small {
                Triangle().fill(.white).overlay { Triangle().stroke(.white, style: StrokeStyle(lineWidth: 18, lineJoin: .round)) }
                    .frame(width: 98, height: 112).offset(x: 10)
            }
        }
        .frame(width: 1024, height: 1024)
    }

    /// Fades in from the left, and ends under the thumb at the upper right.
    var trail: some View {
        let start = 0.1, end = 0.5, width: CGFloat = 92, across: CGFloat = 465
        let head = Circle().offset(x: across / 2).rotation(.degrees(end * 360))
        return ZStack {
            Circle().trim(from: start, to: end)
                .stroke(AngularGradient(stops: [.init(color: color(0x7AD6F8).opacity(0), location: start), .init(color: color(0x7AD6F8), location: 0.3), .init(color: color(0x0388CD), location: 0.44)], center: .center), lineWidth: width)
                .frame(width: across, height: across)
            head.fill(color(0x0388CD)).frame(width: width, height: width)
            head.fill(.white).frame(width: width / 2, height: width / 2)
        }
        .rotationEffect(.degrees(-226))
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
