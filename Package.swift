// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FastLaunchCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FastLaunchCore", targets: ["FastLaunchCore"]),
    ],
    targets: [
        .target(
            name: "FastLaunchCore",
            path: "Sources/FastLaunchCore"
        ),
        .testTarget(
            name: "FastLaunchCoreTests",
            dependencies: ["FastLaunchCore"],
            path: "Tests/FastLaunchCoreTests"
        ),
    ]
)
