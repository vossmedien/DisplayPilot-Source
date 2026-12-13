// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayPilotRecorderHub",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "RecorderHub", targets: ["RecorderHub"])
    ],
    dependencies: [
        .package(path: "../RecorderCore")
    ],
    targets: [
        .target(
            name: "RecorderHub",
            dependencies: [
                .product(name: "RecorderCore", package: "RecorderCore")
            ]
        ),
        .testTarget(
            name: "RecorderHubTests",
            dependencies: ["RecorderHub", "RecorderCore"]
        )
    ]
)
