// swift-tools-version:5.9
import PackageDescription
let package = Package(
    name: "IPAOS",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [.library(name: "IPAOSCore", targets: ["IPAOSCore"])],
    dependencies: [.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0")],
    targets: [
        .target(name: "IPAOSCore", dependencies: [.product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux]))]),
        .testTarget(name: "IPAOSCoreTests", dependencies: ["IPAOSCore"], resources: [.copy("TestVectors")])
    ]
)
