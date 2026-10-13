// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AISwitch",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AISwitchCore"),
        .executableTarget(name: "AISwitch", dependencies: ["AISwitchCore"]),
        .testTarget(name: "AISwitchCoreTests", dependencies: ["AISwitchCore"]),
    ]
)
