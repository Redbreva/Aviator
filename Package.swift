// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Aviator",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "AviatorCore", targets: ["AviatorCore"]),
        .executable(name: "AviatorApp", targets: ["AviatorApp"])
    ],
    dependencies: [
        .package(url: "https://github.com/Redbreva/BBCGameKit.git", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "AviatorCore",
            path: "Sources/AviatorCore"
        ),
        .executableTarget(
            name: "AviatorApp",
            dependencies: [
                "AviatorCore",
                .product(name: "BBCAppShell", package: "BBCGameKit"),
                .product(name: "BBCController", package: "BBCGameKit"),
                .product(name: "BBCIconMask", package: "BBCGameKit"),
            ],
            path: "Sources/AviatorApp",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("GameController"),
                .linkedFramework("CoreHaptics")
            ]
        ),
        .testTarget(
            name: "AviatorCoreTests",
            dependencies: ["AviatorCore"],
            path: "Tests/AviatorCoreTests"
        )
    ]
)
