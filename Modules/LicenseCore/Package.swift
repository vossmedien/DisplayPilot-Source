// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "DisplayPilotLicenseCore",
    platforms: [.macOS("26.0")],
    products: [.library(name: "LicenseCore", targets: ["LicenseCore"])],
    targets: [
        .target(name: "LicenseCore"),
        .testTarget(name: "LicenseCoreTests", dependencies: ["LicenseCore"])
    ]
)
