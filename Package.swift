// swift-tools-version:5.9
import PackageDescription

var products: [Product] = [
    .library(name: "ProcWatchCore", targets: ["ProcWatchCore"]),
]
var targets: [Target] = [
    .target(name: "ProcWatchCore", path: "Sources/ProcWatchCore"),
    .testTarget(
        name: "ProcWatchCoreTests",
        dependencies: ["ProcWatchCore"],
        path: "Tests/ProcWatchCoreTests"
    ),
]

// SwiftPM builds executable targets during `swift test`. Keep the macOS
// executables out of the Linux test build rather than stubbing out the app.
#if os(macOS)
products += [
    .executable(name: "procwatch", targets: ["ProcWatchCLI"]),
    .executable(name: "ProcWatchApp", targets: ["ProcWatchApp"]),
]
targets += [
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
]
#endif

let package = Package(
    name: "ProcWatch",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
