// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "RecorderAI",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "RecorderAI", targets: ["RecorderAI"])
    ],
    dependencies: [
        .package(path: "../RecorderCore"),
        .package(
            url: "https://github.com/argmaxinc/argmax-oss-swift.git",
            exact: "1.1.0"
        )
    ],
    targets: [
        .target(
            name: "RecorderAI",
            dependencies: [
                "RecorderCore",
                .product(name: "WhisperKit", package: "argmax-oss-swift")
            ],
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("FoundationModels"),
                .linkedFramework("Speech")
            ]
        ),
        .testTarget(
            name: "RecorderAITests",
            dependencies: ["RecorderAI", "RecorderCore"]
        )
    ]
)
