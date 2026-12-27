// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TomeZip",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MacRARCore", targets: ["MacRARCore"]),
        .executable(name: "tomezip", targets: ["TomeZipCLI"]),
        .executable(name: "TomeZipApp", targets: ["TomeZipApp"]),
    ],
    targets: [
        .target(
            name: "MacRARCore",
            dependencies: [],
            path: "Sources/MacRARCore"
        ),
        .executableTarget(
            name: "TomeZipCLI",
            dependencies: ["MacRARCore"],
            path: "Sources/MacRARCLI"
        ),
        .executableTarget(
            name: "TomeZipApp",
            dependencies: ["MacRARCore"],
            path: "Sources/MacRARApp"
        )
    ]
)
