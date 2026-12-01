// swift-tools-version: 6.4
import PackageDescription

// Task 1.3 spike (throwaway), candidate A: swift-nio-imap's parser and client handler, our own
// session on top, over swift-nio-transport-services (Network.framework TLS).
let package = Package(
    name: "IMAPSpikeA",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [
        .library(name: "SpikeA", targets: ["SpikeA"]),
        .executable(name: "imap-spike-a", targets: ["imap-spike-a"]),
    ],
    dependencies: [
        .package(path: "../Shared"),
        .package(url: "https://github.com/apple/swift-nio-imap", exact: "0.5.0"),
        .package(url: "https://github.com/apple/swift-nio-transport-services", exact: "1.28.0"),
        .package(url: "https://github.com/apple/swift-nio", from: "2.105.0"),
    ],
    targets: [
        .target(
            name: "SpikeA",
            dependencies: [
                .product(name: "SpikeShared", package: "Shared"),
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
            ]
        ),
        .executableTarget(
            name: "imap-spike-a",
            dependencies: ["SpikeA", .product(name: "SpikeShared", package: "Shared")]
        ),
        .testTarget(
            name: "SpikeATests",
            dependencies: [
                "SpikeA",
                .product(name: "SpikeShared", package: "Shared"),
                .product(name: "SpikeReplay", package: "Shared"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
