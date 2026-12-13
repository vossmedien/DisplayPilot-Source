// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayPilotRecorderCapture",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "RecorderCapture", targets: ["RecorderCapture"])
    ],
    dependencies: [
        .package(path: "../RecorderCore")
    ],
    targets: [
        .target(
            name: "RecorderCapture",
            dependencies: [
                .product(name: "RecorderCore", package: "RecorderCore")
            ],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("VideoToolbox")
            ]
        ),
        .testTarget(
            name: "RecorderCaptureTests",
            dependencies: ["RecorderCapture"]
        )
    ]
)
