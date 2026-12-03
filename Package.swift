// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Synthon",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SynthonCore", targets: ["SynthonCore"]),
        .executable(name: "SynthonApp", targets: ["SynthonApp"]),
        .executable(name: "SynthonCoreTests", targets: ["SynthonCoreTests"])
    ],
    targets: [
        .target(name: "SynthonCore"),
        .executableTarget(name: "SynthonApp", dependencies: ["SynthonCore"]),
        .executableTarget(name: "SynthonCoreTests", dependencies: ["SynthonCore"])
    ]
)
