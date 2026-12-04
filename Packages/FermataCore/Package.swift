// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataCore",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [
        .library(name: "FermataCore", targets: ["FermataCore"]),
        .library(name: "FermataFixtures", targets: ["FermataFixtures"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1"),
    ],
    targets: [
        .target(name: "FermataCore", dependencies: [.product(name: "GRDB", package: "GRDB.swift")]),
        .target(
            name: "FermataFixtures",
            dependencies: ["FermataCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "FermataCoreTests",
            // FermataFixtures for the stand-in summary model (spec section 15).
            dependencies: ["FermataCore", "FermataFixtures", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(name: "FermataFixturesTests", dependencies: ["FermataCore", "FermataFixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
