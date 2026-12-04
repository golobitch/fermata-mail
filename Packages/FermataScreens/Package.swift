// swift-tools-version: 6.4
import PackageDescription

// The logic behind the app's screens: the models the views draw from, navigation, formatters
// and the app's hold on the store and sync engine. No UI framework, so the v2 iPhone app can
// share it; the Mac app keeps its views and the AppKit parts of Compose.
let package = Package(
    name: "FermataScreens",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "FermataScreens", targets: ["FermataScreens"])],
    dependencies: [
        .package(path: "../FermataCore"),
        .package(path: "../FermataSync"),
        // Tests only: the summary leak test reads every table before and after (RF-S-1).
        .package(url: "https://github.com/groue/GRDB.swift", exact: "7.12.1"),
    ],
    targets: [
        .target(
            name: "FermataScreens",
            dependencies: [
                .product(name: "FermataCore", package: "FermataCore"),
                .product(name: "FermataFixtures", package: "FermataCore"),
                .product(name: "FermataSync", package: "FermataSync"),
            ],
            // As in the app target, which this code came from: the screens run on the main actor.
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(
            name: "FermataScreensTests",
            dependencies: [
                "FermataScreens",
                .product(name: "FermataCore", package: "FermataCore"),
                .product(name: "FermataFixtures", package: "FermataCore"),
                .product(name: "FermataSync", package: "FermataSync"),
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            // Invented message bodies, one per case the dark mode body rule must sort (DM1).
            resources: [.copy("Fixtures")],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
    ],
    swiftLanguageModes: [.v6]
)
