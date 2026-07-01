// swift-tools-version: 5.8

import PackageDescription

let package = Package(
    name: "CodexPeek",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "CodexPeek", targets: ["CodexPeek"]),
        .library(name: "CodexPeekCore", targets: ["CodexPeekCore"])
    ],
    targets: [
        .target(name: "CodexPeekCore", path: "Sources/CodexPeekCore"),
        .executableTarget(
            name: "CodexPeek",
            dependencies: ["CodexPeekCore"],
            path: "Sources/CodexPeek"
        ),
        .testTarget(
            name: "CodexPeekCoreTests",
            dependencies: ["CodexPeekCore"],
            path: "Tests/CodexPeekCoreTests"
        )
    ]
)
