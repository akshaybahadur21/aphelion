// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AphelionCore",
    platforms: [.macOS(.v13), .iOS(.v17), .watchOS(.v10)],
    products: [.library(name: "AphelionCore", targets: ["AphelionCore"])],
    targets: [
        .target(name: "AphelionCore"),
        .testTarget(name: "AphelionCoreTests", dependencies: ["AphelionCore"])
    ]
)
