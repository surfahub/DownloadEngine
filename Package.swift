// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "DownloadEngine",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "DownloadCore", targets: ["DownloadCore"]),
        .executable(name: "DownloadDemo", targets: ["DownloadDemo"])
    ],
    targets: [
        .target(name: "DownloadCore"),
        .executableTarget(name: "DownloadDemo", dependencies: ["DownloadCore"]),
        .testTarget(name: "DownloadCoreTests", dependencies: ["DownloadCore"])
    ]
)
