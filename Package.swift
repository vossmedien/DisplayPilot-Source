// swift-tools-version: 6.3

import PackageDescription
import Foundation

let distributionFlavor = (ProcessInfo.processInfo.environment["DISPLAYPILOT_DISTRIBUTION_FLAVOR"] ?? "internal").lowercased()
let supportedDistributionFlavors = ["internal", "qa", "direct"]
if !supportedDistributionFlavors.contains(distributionFlavor) {
    fatalError("Unsupported DisplayPilot distribution flavor: \(distributionFlavor). App Store builds remain blocked.")
}
let includesSparkle = distributionFlavor == "direct"
let distributionDefine = "DISPLAYPILOT_DISTRIBUTION_\(distributionFlavor.uppercased())"
var displayPilotSwiftSettings: [SwiftSetting] = [.define(distributionDefine)]
if let appIntentsProtocolsFile = ProcessInfo.processInfo.environment[
    "DISPLAYPILOT_APP_INTENTS_PROTOCOLS_FILE"
] {
    guard appIntentsProtocolsFile.hasPrefix("/") else {
        fatalError("DisplayPilot App Intents protocol path must be absolute.")
    }
    displayPilotSwiftSettings.append(.unsafeFlags([
        "-Xfrontend", "-const-gather-protocols-file",
        "-Xfrontend", appIntentsProtocolsFile,
        "-emit-const-values"
    ]))
}
var packageDependencies: [Package.Dependency] = [
    .package(path: "Modules/DisplayHardware"),
    .package(path: "Modules/LicenseCore"),
    .package(path: "Modules/RecorderAI"),
    .package(path: "Modules/RecorderCapture"),
    .package(path: "Modules/RecorderCore"),
    .package(path: "Modules/RecorderExport"),
    .package(path: "Modules/RecorderHub"),
    .package(path: "Modules/SessionSecurity"),
    .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.9.5")
]
var appDependencies: [Target.Dependency] = [
    .product(name: "DisplayHardwareClient", package: "DisplayHardware"),
    .product(name: "DisplayHardwareIPC", package: "DisplayHardware"),
    "DisplayPilotPrivateBridge",
    "DisplayPilotPowerIPC",
    .product(name: "LicenseCore", package: "LicenseCore"),
    .product(name: "RecorderAI", package: "RecorderAI"),
    .product(name: "RecorderCapture", package: "RecorderCapture"),
    .product(name: "RecorderCore", package: "RecorderCore"),
    .product(name: "RecorderExport", package: "RecorderExport"),
    .product(name: "RecorderHub", package: "RecorderHub"),
    .product(name: "SessionSecurity", package: "SessionSecurity")
]

if includesSparkle {
    appDependencies.append(.product(name: "Sparkle", package: "Sparkle"))
}

let package = Package(
    name: "DisplayPilot",
    defaultLocalization: "de",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "DisplayPilot", targets: ["DisplayPilot"]),
        .executable(name: "DisplayPilotScriptRunner", targets: ["DisplayPilotScriptRunner"]),
        .executable(name: "DisplayPilotPowerHelper", targets: ["DisplayPilotPowerHelper"]),
        .executable(name: "DisplayPilotHardwareXPC", targets: ["DisplayPilotHardwareXPC"]),
        .executable(name: "DisplayPilotHardwareHangXPC", targets: ["DisplayPilotHardwareHangXPC"]),
        .executable(
            name: "DisplayHardwareXPCHardDeadlineTests",
            targets: ["DisplayHardwareXPCHardDeadlineTests"]
        ),
        .executable(name: "DisplayPilotDDCParserCTests", targets: ["DisplayPilotDDCParserCTests"])
    ],
    dependencies: packageDependencies,
    targets: [
        .target(
            name: "DisplayPilotPowerIPC",
            path: "Sources/DisplayPilotPowerIPC",
            linkerSettings: [.linkedFramework("Security")]
        ),
        .executableTarget(
            name: "DisplayPilotPowerHelper",
            dependencies: ["DisplayPilotPowerIPC"],
            path: "Sources/DisplayPilotPowerHelper",
            linkerSettings: [
                .linkedFramework("Security"),
                .linkedFramework("IOKit"),
                .linkedFramework("SystemConfiguration")
            ]
        ),
        .target(
            name: "DisplayPilotPrivateBridge",
            path: "Sources/DisplayPilotPrivateBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreFoundation"),
                .linkedLibrary("objc")
            ]
        ),
        .target(
            name: "DisplayPilotDDCProtocol",
            path: "Sources/DisplayPilotDDCProtocol",
            publicHeadersPath: "include"
        ),
        .target(
            name: "DisplayPilotDDC",
            dependencies: ["DisplayPilotDDCProtocol"],
            path: "Sources/DisplayPilotDDC",
            publicHeadersPath: ".",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .executableTarget(
            name: "DisplayPilot",
            dependencies: appDependencies,
            path: "Sources/DisplayPilot",
            resources: [
                .process("Resources")
            ],
            swiftSettings: displayPilotSwiftSettings,
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("CloudKit"),
                .linkedFramework("Security"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("Speech"),
                .linkedFramework("VideoToolbox"),
                .linkedFramework("AVKit"),
                .linkedFramework("LinkPresentation"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("CoreWLAN"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "DisplayPilotScriptRunner",
            path: "Sources/DisplayPilotScriptRunner",
            linkerSettings: [
                .linkedFramework("JavaScriptCore")
            ]
        ),
        .executableTarget(
            name: "DisplayPilotHardwareXPC",
            dependencies: [
                .product(name: "DisplayHardwareIPC", package: "DisplayHardware"),
                "DisplayPilotDDC"
            ],
            path: "Sources/DisplayPilotHardwareXPC"
        ),
        .executableTarget(
            name: "DisplayPilotHardwareHangXPC",
            dependencies: [
                .product(name: "DisplayHardwareIPC", package: "DisplayHardware")
            ],
            path: "Sources/DisplayPilotHardwareHangXPC"
        ),
        .testTarget(
            name: "DisplayPilotTests",
            dependencies: [
                .product(name: "DisplayHardwareIPC", package: "DisplayHardware"),
                "DisplayPilot"
            ],
            path: "Tests/DisplayPilotTests"
        ),
        .executableTarget(
            name: "DisplayPilotDDCParserCTests",
            dependencies: ["DisplayPilotDDCProtocol"],
            path: "Tests/DisplayPilotDDCParserCTests"
        ),
        .executableTarget(
            name: "DisplayHardwareXPCHardDeadlineTests",
            dependencies: [
                .product(name: "DisplayHardwareClient", package: "DisplayHardware"),
                .product(name: "DisplayHardwareIPC", package: "DisplayHardware")
            ],
            path: "Tests/DisplayHardwareXPCHardDeadlineTests"
        )
    ]
)
