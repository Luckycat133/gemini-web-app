// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GeminiWebStudio",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "GeminiWebCoreKit",
            targets: ["GeminiWebCoreKit"]
        ),
        .executable(
            name: "GeminiWebStudio",
            targets: ["GeminiWebStudio"]
        ),
    ],
    targets: [
        .target(
            name: "GeminiWebCoreKit",
            path: "Sources/GeminiWebCoreKit",
            resources: [.process("Resources")]
        ),
        .executableTarget(
            name: "GeminiWebStudio",
            dependencies: ["GeminiWebCoreKit"],
            path: "Sources/GeminiWebStudio"
        ),
        .testTarget(
            name: "GeminiWebCoreKitTests",
            dependencies: ["GeminiWebCoreKit"],
            path: "Tests/GeminiWebCoreKitTests"
        ),
    ]
)
