// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "RobOSAssistant",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool requires a single library product representing the iOS/iPadOS application.
        .library(
            name: "RobOSAssistant",
            targets: ["RobOSAssistant"]
        ),
    ],
    targets: [
        .target(
            name: "RobOSAssistantCore"
        ),
        .target(
            name: "RobOSAssistant",
            dependencies: ["RobOSAssistantCore"]
        ),
        .testTarget(
            name: "RobOSAssistantCoreTests",
            dependencies: ["RobOSAssistantCore"]
        ),
    ]
)
