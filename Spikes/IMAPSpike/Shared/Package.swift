// swift-tools-version: 6.4
import PackageDescription

// Task 1.3 spike (throwaway): what both candidates share. Deleted when the decision is recorded.
let package = Package(
    name: "IMAPSpikeShared",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [
        .library(name: "SpikeShared", targets: ["SpikeShared"]),
        .library(name: "SpikeReplay", targets: ["SpikeReplay"]),
    ],
    dependencies: [.package(url: "https://github.com/apple/swift-nio", from: "2.105.0")],
    targets: [
        .target(name: "SpikeShared"),
        .target(
            name: "SpikeReplay",
            dependencies: [
                "SpikeShared",
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ]
        ),
        .testTarget(name: "SpikeSharedTests", dependencies: ["SpikeShared"]),
    ],
    swiftLanguageModes: [.v6]
)
