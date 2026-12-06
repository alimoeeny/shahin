// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "ProcWatch",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "procwatch", targets: ["ProcWatchCLI"]),
        .executable(name: "ProcWatchApp", targets: ["ProcWatchApp"]),
        .library(name: "ProcWatchCore", targets: ["ProcWatchCore"]),
    ],
    targets: [
        .target(
            name: "ProcWatchCore",
            path: "Sources/ProcWatchCore"
        ),
        .executableTarget(
            name: "ProcWatchCLI",
            dependencies: ["ProcWatchCore"],
            path: "Sources/ProcWatchCLI"
        ),
        .executableTarget(
            name: "ProcWatchApp",
            dependencies: ["ProcWatchCore"],
            path: "App"
        ),
        .testTarget(
            name: "ProcWatchCoreTests",
            dependencies: ["ProcWatchCore"],
            path: "Tests/ProcWatchCoreTests"
        ),
    ]
)
