// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayPilotRecorderCore",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "RecorderCore", targets: ["RecorderCore"])
    ],
    targets: [
        .target(name: "RecorderCore"),
        .testTarget(name: "RecorderCoreTests", dependencies: ["RecorderCore"])
    ]
)
