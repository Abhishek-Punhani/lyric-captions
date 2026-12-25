// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LyricCaptions",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "LyricCaptions", targets: ["LyricCaptions"])],
    targets: [
        // Pure logic: finding, choosing, timing and spelling lyrics. No windows.
        .target(name: "LyricsCore"),
        // System-wide key combinations.
        .target(name: "KeyShortcuts"),
        // The caption window, settings, translation and the link to the Chrome extension.
        .target(name: "CaptionsKit", dependencies: ["LyricsCore", "KeyShortcuts"]),
        .executableTarget(name: "LyricCaptions", dependencies: ["CaptionsKit"]),
        .testTarget(name: "CaptionsKitTests", dependencies: ["CaptionsKit", "LyricsCore", "KeyShortcuts"]),
        .testTarget(name: "LyricsCoreTests", dependencies: ["LyricsCore"]),
    ],
    swiftLanguageModes: [.v6]
)
