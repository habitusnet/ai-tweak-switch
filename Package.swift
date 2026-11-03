// swift-tools-version: 6.3
import PackageDescription

let package = Package(
    name: "AISwitch",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.32.3", traits: []),
        .package(url: "https://github.com/ml-explore/mlx-swift", exact: "0.32.3"),
        .package(url: "https://github.com/huggingface/swift-transformers", exact: "1.3.0"),
    ],
    targets: [
        .target(name: "AISwitchCore", resources: [.process("Resources")]),
        .target(name: "AISwitchInference", dependencies: [
            "AISwitchCore",
            .product(name: "MLXLLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "MLX", package: "mlx-swift"),
            .product(name: "Tokenizers", package: "swift-transformers"),
        ]),
        .executableTarget(name: "AISwitch", dependencies: ["AISwitchCore", "AISwitchInference"]),
        .executableTarget(name: "AISwitchSmoke", dependencies: ["AISwitchCore", "AISwitchInference"]),
        .testTarget(name: "AISwitchCoreTests", dependencies: ["AISwitchCore"], resources: [.copy("Fixtures")]),
        .testTarget(name: "AISwitchTests", dependencies: ["AISwitch", "AISwitchCore", "AISwitchInference"]),
    ],
    swiftLanguageModes: [.v5]
)
