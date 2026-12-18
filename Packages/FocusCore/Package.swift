// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FocusCore",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "FocusCore", targets: ["FocusCore"]),
    ],
    targets: [
        .target(name: "FocusCore"),
        .testTarget(
            name: "FocusCoreTests",
            dependencies: ["FocusCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
