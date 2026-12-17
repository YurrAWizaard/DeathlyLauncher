// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DeathlyLauncher",
    platforms: [.macOS(.v13)],
    products: [.library(name: "LauncherCore", targets: ["LauncherCore"])],
    targets: [
        .target(name: "LauncherCore"),
        .testTarget(name: "LauncherCoreTests", dependencies: ["LauncherCore"])
    ]
)
