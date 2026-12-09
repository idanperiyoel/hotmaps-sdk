// swift-tools-version:5.7
// Root manifest so Swift Package Manager can install straight from this repo:
//   Xcode → File → Add Package Dependencies → https://github.com/idanperiyoel/hotmaps-sdk
// The sources live in ios/.
import PackageDescription

let package = Package(
    name: "HotMaps",
    platforms: [
        .iOS(.v13),
    ],
    products: [
        .library(name: "HotMaps", targets: ["HotMaps"]),
    ],
    targets: [
        .target(
            name: "HotMaps",
            path: "ios/Sources/HotMaps"
        ),
        .testTarget(
            name: "HotMapsTests",
            dependencies: ["HotMaps"],
            path: "ios/Tests/HotMapsTests"
        ),
    ]
)
