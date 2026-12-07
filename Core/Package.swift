// swift-tools-version: 6.0
import PackageDescription

// DimCore: the pure, unit-tested idle/dim state machine and watchdog policy.
// DimSystem: the macOS implementations of DimCore's protocols (private
// DisplayServices, gamma tables, CGEventSource idle time, power assertions).
let package = Package(
    name: "DimCore",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DimCore", targets: ["DimCore"]),
        .library(name: "DimSystem", targets: ["DimSystem"]),
    ],
    targets: [
        .target(name: "DimCore"),
        .target(name: "DimSystem", dependencies: ["DimCore"]),
        .testTarget(name: "DimCoreTests", dependencies: ["DimCore"]),
        // Runs against the real system, read-only: it never changes the
        // brightness or the gamma of a real display.
        .testTarget(name: "DimSystemTests", dependencies: ["DimSystem", "DimCore"]),
    ]
)
