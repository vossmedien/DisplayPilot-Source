// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "SessionSecurity",
    platforms: [.macOS("14.0")],
    products: [
        .library(name: "SessionSecurity", targets: ["SessionSecurity"])
    ],
    targets: [
        .target(
            name: "SessionSecurity",
            linkerSettings: [.linkedFramework("CoreGraphics")]
        ),
        .testTarget(
            name: "SessionSecurityTests",
            dependencies: ["SessionSecurity"]
        )
    ]
)
