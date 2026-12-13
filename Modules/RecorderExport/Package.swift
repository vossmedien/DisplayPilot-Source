// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayPilotRecorderExport",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "RecorderExport", targets: ["RecorderExport"])
    ],
    dependencies: [
        .package(path: "../RecorderCore")
    ],
    targets: [
        .target(
            name: "RecorderExport",
            dependencies: [
                .product(name: "RecorderCore", package: "RecorderCore")
            ],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("VideoToolbox")
            ]
        ),
        .testTarget(
            name: "RecorderExportTests",
            dependencies: ["RecorderExport"]
        )
    ]
)
