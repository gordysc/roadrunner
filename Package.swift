// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Roadrunner",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "RoadrunnerCore"),
        .executableTarget(name: "Roadrunner", dependencies: ["RoadrunnerCore"]),
        .testTarget(name: "RoadrunnerCoreTests", dependencies: ["RoadrunnerCore"]),
    ]
)
