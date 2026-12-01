// swift-tools-version: 6.4
import PackageDescription

// Task 1.3 spike (throwaway), candidate B: SwiftMail's IMAP client, adapted to the spike's protocol.
let package = Package(
    name: "IMAPSpikeB",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [
        .library(name: "SpikeB", targets: ["SpikeB"]),
        .executable(name: "imap-spike-b", targets: ["imap-spike-b"]),
    ],
    dependencies: [
        .package(path: "../Shared"),
        // Tag 1.18.0's commit: SwiftPM refuses it as a version, because it pins swift-nio-imap to a commit.
        .package(url: "https://github.com/Cocoanetics/SwiftMail", revision: "3b09f6e7de8273c19fb5c8f296cd2bdecc55c99e"),
        // The swift-nio-imap commit SwiftMail 1.18.0 pins (for the test's client handler).
        .package(url: "https://github.com/apple/swift-nio-imap", revision: "14ad3887dab9ca5aba38ee0ace18fddf40e9491f"),
        .package(url: "https://github.com/apple/swift-nio", from: "2.105.0"),
        .package(url: "https://github.com/apple/swift-log", from: "1.11.0"),
    ],
    targets: [
        .target(
            name: "SpikeB",
            dependencies: [
                .product(name: "SpikeShared", package: "Shared"),
                .product(name: "SwiftMail", package: "SwiftMail"),
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
            ]
        ),
        .executableTarget(
            name: "imap-spike-b",
            dependencies: [
                "SpikeB",
                .product(name: "SpikeShared", package: "Shared"),
                .product(name: "Logging", package: "swift-log"),
            ]
        ),
        .testTarget(
            name: "SpikeBTests",
            dependencies: [
                "SpikeB",
                .product(name: "SpikeShared", package: "Shared"),
                .product(name: "SpikeReplay", package: "Shared"),
                .product(name: "SwiftMail", package: "SwiftMail"),
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
