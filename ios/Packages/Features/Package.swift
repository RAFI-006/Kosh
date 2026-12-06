// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Features",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "Features", targets: ["Features"]),
    ],
    dependencies: [
        .package(path: "../Domain"),
        .package(path: "../Core"),
        .package(path: "../AI"),
        .package(path: "../DesignSystem"),
    ],
    targets: [
        .target(name: "Features", dependencies: ["Domain", "Core", "AI", "DesignSystem"]),
        .testTarget(name: "FeaturesTests", dependencies: ["Features", "Domain", "Core", "AI"]),
    ]
)
