// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "JafatanCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "JafatanCore", targets: ["JafatanCore"])
    ],
    targets: [
        .target(name: "JafatanCore"),
        .testTarget(name: "JafatanCoreTests", dependencies: ["JafatanCore"])
    ]
)
