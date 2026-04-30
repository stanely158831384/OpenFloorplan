// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Presentation",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "Presentation", targets: ["Presentation"])
    ],
    dependencies: [
        .package(path: "../AppCore"),
        .package(path: "../DomainServices"),
        .package(path: "../DataTransport")
    ],
    targets: [
        .target(
            name: "Presentation",
            dependencies: ["AppCore", "DomainServices", "DataTransport"]
        ),
        .testTarget(
            name: "PresentationTests",
            dependencies: ["Presentation", "AppCore", "DomainServices", "DataTransport"]
        )
    ]
)
