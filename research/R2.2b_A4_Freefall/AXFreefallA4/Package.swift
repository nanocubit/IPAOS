// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AXFreefallA4",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "AXFreefallA4", targets: ["AXFreefallA4"]),
    ],
    targets: [
        .target(name: "AXFreefallA4"),
        .testTarget(
            name: "AXFreefallA4Tests",
            dependencies: ["AXFreefallA4"]
        ),
    ]
)
