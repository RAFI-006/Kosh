// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KoshData",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "KoshData", targets: ["KoshData"]),
    ],
    dependencies: [
        .package(path: "../Domain"),
    ],
    targets: [
        .target(name: "KoshData", dependencies: ["Domain"]),
        .testTarget(name: "KoshDataTests", dependencies: ["KoshData"]),
    ]
)
