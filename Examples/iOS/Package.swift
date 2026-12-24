// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "PipDemo",
    platforms: [.iOS(.v17)],
    dependencies: [.package(name: "Hive", path: "../..")],
    targets: [
        .executableTarget(
            name: "PipDemo",
            dependencies: [.product(name: "HiveKit", package: "Hive")])
    ])
