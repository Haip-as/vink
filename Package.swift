// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Vink",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Vink", targets: ["Vink"]),
        .executable(name: "vink-hook", targets: ["VinkHook"]),
        .library(name: "VinkCore", targets: ["VinkCore"])
    ],
    targets: [
        .target(
            name: "VinkCore",
            path: "Sources/VinkCore"
        ),
        .executableTarget(
            name: "VinkHook",
            dependencies: ["VinkCore"],
            path: "Sources/VinkHook"
        ),
        .executableTarget(
            name: "Vink",
            dependencies: ["VinkCore"],
            path: "Sources/Vink"
        )
    ]
)
