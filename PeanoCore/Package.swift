// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "PeanoCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [.library(name: "PeanoCore", targets: ["PeanoCore"])],
    targets: [
        .target(name: "PeanoCore"),
        .testTarget(name: "PeanoCoreTests", dependencies: ["PeanoCore"], resources: [.copy("Fixtures")])
    ]
)
