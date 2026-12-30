// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SilkScroll",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SilkScrollCore", targets: ["SilkScrollCore"]),
        .executable(name: "SilkScroll", targets: ["SilkScroll"])
    ],
    targets: [
        .target(
            name: "SilkScrollCore",
            dependencies: []
        ),
        .executableTarget(
            name: "SilkScroll",
            dependencies: ["SilkScrollCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("CoreGraphics")
            ]
        ),
        .testTarget(
            name: "SilkScrollCoreTests",
            dependencies: ["SilkScrollCore"]
        )
    ]
)
