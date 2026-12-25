// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Droidferry",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "FerryCore"),
        .executableTarget(name: "Droidferry", dependencies: ["FerryCore"]),
        .testTarget(name: "FerryCoreTests", dependencies: ["FerryCore"]),
        .testTarget(name: "DroidferryTests", dependencies: ["Droidferry", "FerryCore"]),
    ]
)
