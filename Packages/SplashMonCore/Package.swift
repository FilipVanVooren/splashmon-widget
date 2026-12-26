// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SplashMonCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "SplashMonCore", targets: ["SplashMonCore"])
    ],
    targets: [
        .target(name: "SplashMonCore"),
        .testTarget(name: "SplashMonCoreTests", dependencies: ["SplashMonCore"]),
    ]
)