// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "SpeakerHelper",
    platforms: [.macOS(.v14)],
    targets: [
        // Logic, shapes, drawing, export and the draw-mode model: testable without a screen.
        .target(name: "SpeakerHelperCore"),
        // The app: menu bar, hotkeys, screenshot, overlay window, Settings.
        .executableTarget(name: "SpeakerHelper", dependencies: ["SpeakerHelperCore"]),
        .testTarget(name: "SpeakerHelperCoreTests", dependencies: ["SpeakerHelperCore"]),
    ],
    swiftLanguageModes: [.v5]
)
