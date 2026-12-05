// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FloewCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FloewCore", targets: ["FloewCore"]),
    ],
    targets: [
        .target(
            name: "FloewCore",
            path: "Sources/FloewCore"
        ),
        .testTarget(
            name: "FloewCoreTests",
            dependencies: ["FloewCore"],
            path: "Tests/FloewCoreTests"
        ),
    ]
)
