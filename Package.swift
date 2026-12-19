// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "pocketdmg",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DMGCore", targets: ["DMGCore"]),
        .executable(name: "pocketdmg", targets: ["pocketdmg"])
    ],
    targets: [
        .target(
            name: "DMGCore",
            path: "Sources/DMGCore"
        ),
        .executableTarget(
            name: "pocketdmg",
            dependencies: ["DMGCore"],
            path: "Sources/pocketdmg"
        ),
        .testTarget(
            name: "DMGCoreTests",
            dependencies: ["DMGCore"],
            path: "Tests/DMGCoreTests"
        )
    ]
)
