// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayHardware",
    platforms: [.macOS("14.0")],
    products: [
        .library(name: "DisplayHardwareIPC", targets: ["DisplayHardwareIPC"]),
        .library(name: "DisplayHardwareClient", targets: ["DisplayHardwareClient"]),
        .executable(
            name: "DisplayHardwareClientContractTests",
            targets: ["DisplayHardwareClientContractTests"]
        )
    ],
    targets: [
        .target(name: "DisplayHardwareIPC"),
        .target(
            name: "DisplayHardwareClient",
            dependencies: ["DisplayHardwareIPC"]
        ),
        .executableTarget(
            name: "DisplayHardwareClientContractTests",
            dependencies: ["DisplayHardwareClient", "DisplayHardwareIPC"]
        )
    ]
)
