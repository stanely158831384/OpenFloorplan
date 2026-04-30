// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DataTransport",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "DataTransport", targets: ["DataTransport"])
    ],
    dependencies: [
        .package(path: "../AppCore")
    ],
    targets: [
        .target(name: "DataTransport", dependencies: ["AppCore"]),
        .testTarget(name: "DataTransportTests", dependencies: ["DataTransport", "AppCore"])
    ]
)
