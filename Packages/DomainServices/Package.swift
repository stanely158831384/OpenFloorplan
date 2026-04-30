// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "DomainServices",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "DomainServices", targets: ["DomainServices"])
    ],
    dependencies: [
        .package(path: "../AppCore")
    ],
    targets: [
        .target(name: "DomainServices", dependencies: ["AppCore"]),
        .testTarget(name: "DomainServicesTests", dependencies: ["DomainServices", "AppCore"])
    ]
)
