// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataSync",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "FermataSync", targets: ["FermataSync"])],
    dependencies: [
        .package(path: "../FermataCore"),
        // IMAP parsing and the client handler (task 1.3 decision); our own session on top.
        .package(url: "https://github.com/apple/swift-nio-imap", exact: "0.5.0"),
        .package(url: "https://github.com/apple/swift-nio-transport-services", exact: "1.28.0"),
        .package(url: "https://github.com/apple/swift-nio", from: "2.105.0"),
        .package(url: "https://github.com/apple/swift-collections", from: "1.4.0"),
    ],
    targets: [
        .target(
            name: "FermataSync",
            dependencies: [
                "FermataCore",
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOConcurrencyHelpers", package: "swift-nio"),
                .product(name: "NIOTransportServices", package: "swift-nio-transport-services"),
                // Used through NIOIMAP's types (BODYSTRUCTURE parameters, ByteBufferView as bytes).
                // Xcode links FermataSync into the app as a dynamic product, which links only the
                // dependencies declared here.
                .product(name: "OrderedCollections", package: "swift-collections"),
                .product(name: "NIOFoundationCompat", package: "swift-nio"),
            ]
        ),
        .testTarget(
            name: "FermataSyncTests",
            dependencies: [
                "FermataSync", "FermataCore",
                .product(name: "NIOIMAP", package: "swift-nio-imap"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOEmbedded", package: "swift-nio"),
            ],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
