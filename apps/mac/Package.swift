// swift-tools-version: 6.2
// Gitwork for Mac (decisions 013, 040, 041, 043): AppKit + TextKit 2, no web view, no SwiftUI. One
// third-party package: Sparkle, for updates (decision 041). Build the .app with scripts/bundle.sh.
import PackageDescription

let package = Package(
    name: "GitworkMac",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Gitwork", targets: ["GitworkApp"]),
    ],
    dependencies: [
        // Exact pin: the binary's checksum is in Package.resolved.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // Foundation only: models, API client, store, text port, keymap. Testable without AppKit.
        .target(name: "GitworkCore"),
        .executableTarget(name: "GitworkApp", dependencies: ["GitworkCore", .product(name: "Sparkle", package: "Sparkle")]),
        .testTarget(name: "GitworkCoreTests", dependencies: ["GitworkCore"], exclude: ["Fixtures"]),
        // The editor half of the round-trip suite, through a real TextKit 2 NSTextView.
        .testTarget(name: "GitworkAppTests", dependencies: ["GitworkApp", "GitworkCore"]),
    ]
)
