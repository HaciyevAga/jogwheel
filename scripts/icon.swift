// Draws Resources/AppIcon.icns. Run: swift scripts/icon.swift
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous).fill(Color(red: 0.118, green: 0.357, blue: 0.400)).frame(width: 824, height: 824)
            Circle().fill(Color(red: 0.945, green: 0.957, blue: 0.941)).frame(width: 640, height: 640)
            ForEach(0..<24) { i in
                let main = i == 2
                Capsule().fill(main ? Color(red: 0.949, green: 0.718, blue: 0.020) : Color(red: 0.063, green: 0.227, blue: 0.263).opacity(0.35))
                    .frame(width: main ? 30 : 11, height: main ? 88 : 36).offset(y: main ? -258 : -284).rotationEffect(.degrees(Double(i) * 15))
            }
            Circle().fill(Color(red: 0.118, green: 0.357, blue: 0.400)).frame(width: 236, height: 236)
        }
        .frame(width: 1024, height: 1024)
    }
}

MainActor.assumeIsolated {
    do {
        let set = FileManager.default.temporaryDirectory.appending(path: "Jogwheel-\(UUID().uuidString).iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let renderer = ImageRenderer(content: Icon())
                renderer.scale = CGFloat(size * scale) / 1024
                let png = NSBitmapImageRep(cgImage: renderer.cgImage!).representation(using: .png, properties: [:])!
                try png.write(to: set.appending(path: "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
            }
        }
        let tool = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"])
        tool.waitUntilExit()
        try FileManager.default.removeItem(at: set)
        exit(tool.terminationStatus)
    } catch { fatalError("\(error)") }
}
