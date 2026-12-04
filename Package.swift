// swift-tools-version: 6.0

import Foundation
import PackageDescription

let cltTestingPluginPath = "/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing"
let testSwiftSettings: [SwiftSetting] = FileManager.default.fileExists(atPath: cltTestingPluginPath)
    ? [.unsafeFlags(["-plugin-path", cltTestingPluginPath])]
    : []

let package = Package(
    name: "ClipCraft",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ClipCraftCore",
            targets: ["ClipCraftCore"]
        ),
        .executable(
            name: "ClipCraftApp",
            targets: ["ClipCraftApp"]
        )
    ],
    targets: [
        .target(
            name: "ClipCraftCore",
            path: "Sources/ClipCraftCore",
            resources: [
                .process("Resources")
            ]
        ),
        .executableTarget(
            name: "ClipCraftApp",
            dependencies: ["ClipCraftCore"],
            path: "Sources/ClipCraftApp"
        ),
        .testTarget(
            name: "ClipCraftCoreTests",
            dependencies: ["ClipCraftCore"],
            path: "Tests/ClipCraftCoreTests",
            swiftSettings: testSwiftSettings
        )
    ]
)
