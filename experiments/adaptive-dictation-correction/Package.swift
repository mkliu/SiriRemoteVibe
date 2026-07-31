// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "AdaptiveDictationCorrection",
    platforms: [.macOS(.v11)],
    products: [
        .library(name: "AdaptiveCorrectionCore", targets: ["AdaptiveCorrectionCore"]),
        .executable(name: "adaptive-correction", targets: ["AdaptiveCorrectionCLI"]),
    ],
    targets: [
        .target(name: "AdaptiveCorrectionCore"),
        .executableTarget(
            name: "AdaptiveCorrectionCLI",
            dependencies: ["AdaptiveCorrectionCore"]
        ),
        .testTarget(
            name: "AdaptiveCorrectionCoreTests",
            dependencies: ["AdaptiveCorrectionCore"]
        ),
    ]
)
