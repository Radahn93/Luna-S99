// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "S99Studio",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "S99Core", targets: ["S99Core"]),
        .executable(name: "S99Studio", targets: ["S99StudioApp"])
    ],
    targets: [
        .target(
            name: "S99Core",
            path: "Sources/S99Core",
            linkerSettings: [
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("CoreBluetooth")
            ]
        ),
        .executableTarget(
            name: "S99StudioApp",
            dependencies: ["S99Core"],
            path: "Sources/S99StudioApp",
            resources: [
                .process("Resources")
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("ApplicationServices")
            ]
        ),
        // A keyboard that exists only in memory and can be told to misbehave.
        .target(
            name: "SimulatedKeyboard",
            dependencies: ["S99Core"],
            path: "Tests/SimulatedKeyboard"
        ),
        .testTarget(
            name: "S99CoreTests",
            dependencies: ["S99Core", "SimulatedKeyboard"],
            path: "Tests/S99CoreTests"
        ),
        .testTarget(
            name: "S99StudioAppTests",
            dependencies: ["S99StudioApp", "S99Core", "SimulatedKeyboard"],
            path: "Tests/S99StudioAppTests"
        )
    ]
)
