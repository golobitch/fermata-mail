// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataSync",
    platforms: [.macOS(.v27), .iOS(.v27)],
    products: [.library(name: "FermataSync", targets: ["FermataSync"])],
    dependencies: [.package(path: "../FermataCore")],
    targets: [
        .target(name: "FermataSync", dependencies: ["FermataCore"]),
        .testTarget(name: "FermataSyncTests", dependencies: ["FermataSync", "FermataCore"]),
    ],
    swiftLanguageModes: [.v6]
)
