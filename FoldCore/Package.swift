// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FoldCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "FoldCore", targets: ["FoldCore"])
    ],
    targets: [
        .target(name: "FoldCore", resources: [.process("Resources")]),
        .testTarget(name: "FoldCoreTests", dependencies: ["FoldCore"])
    ]
)
