// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "LocalCinema",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v14), .tvOS(.v17)],
    products: [
        // 扫描、解析、进度、播放兼容：不含任何界面代码，以后的 Apple TV 版可以直接引用。
        .library(name: "LocalCinemaCore", targets: ["LocalCinemaCore"]),
    ],
    targets: [
        .target(name: "LocalCinemaCore"),
        .executableTarget(name: "LocalCinema", dependencies: ["LocalCinemaCore"]),
        .testTarget(name: "LocalCinemaCoreTests", dependencies: ["LocalCinemaCore"]),
    ]
)
