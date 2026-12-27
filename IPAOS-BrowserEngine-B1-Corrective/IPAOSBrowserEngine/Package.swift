// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IPAOSBrowserEngine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "IPAOSBrowserEngine", targets: ["IPAOSBrowserEngine"])],
    targets: [
        .target(
            name: "IPAOSBrowserEngine",
            swiftSettings: [.enableUpcomingFeature("StrictConcurrency")]
        ),
        .testTarget(name: "IPAOSBrowserEngineTests", dependencies: ["IPAOSBrowserEngine"])
    ]
)
