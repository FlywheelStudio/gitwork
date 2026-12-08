// swift-tools-version: 6.0
// Gitwork for Mac (decision 013, docs/decisions/039-mac-app-v1.md): AppKit + TextKit 2, no web view, no
// SwiftUI, no third-party packages. Build the .app with scripts/bundle.sh.
import PackageDescription

let package = Package(
    name: "GitworkMac",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Gitwork", targets: ["GitworkApp"]),
    ],
    targets: [
        // Foundation only: models, API client, store, text port, keymap. Testable without AppKit.
        .target(name: "GitworkCore"),
        .executableTarget(name: "GitworkApp", dependencies: ["GitworkCore"]),
        .testTarget(name: "GitworkCoreTests", dependencies: ["GitworkCore"], exclude: ["Fixtures"]),
        // The editor half of the round-trip suite, through a real TextKit 2 NSTextView.
        .testTarget(name: "GitworkAppTests", dependencies: ["GitworkApp", "GitworkCore"]),
    ]
)
