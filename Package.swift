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
    targets: [
        .target(
            name: "AviatorCore",
            path: "Sources/AviatorCore"
        ),
        .executableTarget(
            name: "AviatorApp",
            dependencies: ["AviatorCore"],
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
