// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Raskladka",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure switching logic: no AppKit, no event taps, fully unit-tested.
        .target(name: "RaskladkaCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        // The menu-bar app: event tap, input sources, spell checker, menu.
        .executableTarget(
            name: "Raskladka",
            dependencies: ["RaskladkaCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "RaskladkaCoreTests",
            dependencies: ["RaskladkaCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
