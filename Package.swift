// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Hive",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Hive", targets: ["HiveDesktop"]),
        .library(name: "HiveKit", targets: ["Hive"]),
    ],
    targets: [
        .target(name: "HiveEngine", publicHeadersPath: "include"),
        .target(
            name: "Hive", dependencies: ["HiveEngine"],
            resources: [
                .copy("Web/player.js"), .copy("Web/runner.js"), .copy("Web/runner.css"), .copy("Web/crowd.js"),
            ]),
        .executableTarget(name: "HiveDesktop", dependencies: ["Hive"]),
        .testTarget(name: "HiveTests", dependencies: ["Hive", "HiveEngine"], resources: [.copy("Fixtures")]),
    ],
    cxxLanguageStandard: .cxx20
)
