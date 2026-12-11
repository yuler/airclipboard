// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirClipKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AirClipKit", targets: ["AirClipKit"]),
    ],
    targets: [
        .target(name: "AirClipKit"),
        .testTarget(name: "AirClipKitTests", dependencies: ["AirClipKit"]),
    ]
)
