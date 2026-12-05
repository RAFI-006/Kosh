// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AI",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "AI", targets: ["AI"]),
    ],
    dependencies: [
        .package(path: "../Domain"),
    ],
    targets: [
        .target(name: "AI", dependencies: ["Domain"]),
        .testTarget(name: "AITests", dependencies: ["AI"]),
    ]
)
