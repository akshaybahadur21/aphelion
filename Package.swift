// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AphelionCore",
    products: [.library(name: "AphelionCore", targets: ["AphelionCore"])],
    targets: [
        .target(name: "AphelionCore"),
        .testTarget(name: "AphelionCoreTests", dependencies: ["AphelionCore"])
    ]
)
