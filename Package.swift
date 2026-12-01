// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GymBoyCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "GymBoyCore", targets: ["GymBoyCore"]),
    ],
    targets: [
        .target(
            name: "GymBoyCore",
            path: "Sources/GymBoyCore"
        ),
        .testTarget(
            name: "GymBoyCoreTests",
            dependencies: ["GymBoyCore"],
            path: "Tests/GymBoyCoreTests"
        ),
    ]
)
