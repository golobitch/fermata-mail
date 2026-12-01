// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataCore",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "FermataCore", targets: ["FermataCore"])],
    targets: [
        .target(name: "FermataCore"),
        .testTarget(name: "FermataCoreTests", dependencies: ["FermataCore"]),
    ],
    swiftLanguageModes: [.v6]
)
