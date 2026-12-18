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

#if os(macOS)
package.dependencies.append(.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"))
package.products.append(.executable(name: "DeathlyLauncher", targets: ["DeathlyLauncher"]))
package.targets.append(.executableTarget(
    name: "DeathlyLauncher",
    dependencies: ["LauncherCore", .product(name: "Sparkle", package: "Sparkle")],
    linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
))
#endif
