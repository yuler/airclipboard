// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AirClipboardKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "AirClipboardKit", targets: ["AirClipboardKit"]),
    ],
    targets: [
        .target(name: "AirClipboardKit"),
        .testTarget(name: "AirClipboardKitTests", dependencies: ["AirClipboardKit"]),
    ]
)
