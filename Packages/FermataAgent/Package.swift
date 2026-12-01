// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "FermataAgent",
    platforms: [.macOS(.v27)],
    products: [.library(name: "FermataAgent", targets: ["FermataAgent"])],
    dependencies: [.package(path: "../FermataCore")],
    targets: [
        .target(name: "FermataAgent", dependencies: ["FermataCore"]),
        .testTarget(name: "FermataAgentTests", dependencies: ["FermataAgent"]),
    ],
    swiftLanguageModes: [.v6]
)
