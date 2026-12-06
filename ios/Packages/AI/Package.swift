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
        // Only for KoshMoney, to write amounts the Indian way in replies.
        .package(path: "../DesignSystem"),
    ],
    targets: [
        .target(name: "AI", dependencies: ["Domain", "DesignSystem"]),
        .testTarget(name: "AITests", dependencies: ["AI", "Domain"]),
    ]
)
