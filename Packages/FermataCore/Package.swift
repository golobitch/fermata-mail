// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataCore",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [
        .library(name: "FermataCore", targets: ["FermataCore"]),
        .library(name: "FermataFixtures", targets: ["FermataFixtures"]),
    ],
    targets: [
        .target(name: "FermataCore"),
        .target(
            name: "FermataFixtures",
            dependencies: ["FermataCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(name: "FermataCoreTests", dependencies: ["FermataCore"]),
        .testTarget(name: "FermataFixturesTests", dependencies: ["FermataCore", "FermataFixtures"]),
    ],
    swiftLanguageModes: [.v6]
)
