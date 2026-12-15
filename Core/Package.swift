// swift-tools-version: 5.9
import PackageDescription

// Planning logic with no UI and no database, so it can be unit-tested on its own.
let package = Package(
    name: "LifeResetCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LifeResetCore", targets: ["LifeResetCore"])
    ],
    targets: [
        .target(name: "LifeResetCore"),
        .testTarget(name: "LifeResetCoreTests", dependencies: ["LifeResetCore"])
    ]
)
