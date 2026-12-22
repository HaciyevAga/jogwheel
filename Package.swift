// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Jogwheel",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(name: "Jogwheel", swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "JogwheelTests", dependencies: ["Jogwheel"], swiftSettings: [.defaultIsolation(MainActor.self)]),
    ]
)
