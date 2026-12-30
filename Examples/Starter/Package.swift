// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "HiveStarter",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "Hive", path: "../..")],
    targets: [
        .executableTarget(
            name: "HiveStarter",
            dependencies: [.product(name: "HiveKit", package: "Hive")],
            resources: [.copy("Pip.hivepack")])
    ])
