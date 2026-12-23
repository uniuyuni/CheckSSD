// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "CheckSSD",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "CheckSSD", targets: ["CheckSSDApp"])
    ],
    targets: [
        .executableTarget(
            name: "CheckSSDApp",
            path: "Sources/CheckSSDApp"
        ),
        .testTarget(
            name: "CheckSSDAppTests",
            dependencies: ["CheckSSDApp"],
            path: "Tests/CheckSSDAppTests"
        )
    ]
)
