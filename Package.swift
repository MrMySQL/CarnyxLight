// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "CarnyxLight",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CarnyxCore"),
        .executableTarget(name: "CarnyxLight", dependencies: ["CarnyxCore"]),
        .testTarget(name: "CarnyxCoreTests", dependencies: ["CarnyxCore"]),
    ],
    swiftLanguageModes: [.v5]
)
