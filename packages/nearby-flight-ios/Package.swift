// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "RobOSFlightNotifier",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        // xtool requires a single library product representing the iOS/iPadOS application.
        .library(
            name: "RobOSFlightNotifier",
            targets: ["RobOSFlightNotifier"]
        ),
    ],
    targets: [
        .target(
            name: "RobOSFlightCore"
        ),
        .target(
            name: "RobOSFlightNotifier",
            dependencies: ["RobOSFlightCore"]
        ),
        .testTarget(
            name: "RobOSFlightCoreTests",
            dependencies: ["RobOSFlightCore"]
        ),
    ]
)
