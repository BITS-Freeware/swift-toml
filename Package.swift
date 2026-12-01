// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "swift-toml",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(name: "TOML", targets: ["TOML"]),
        .executable(name: "toml-test-decoder", targets: ["toml-test-decoder"]),
        .executable(name: "toml-test-encoder", targets: ["toml-test-encoder"]),
        .executable(name: "toml-bench", targets: ["toml-bench"]),
    ],
    targets: [
        .target(name: "TOML"),
        .executableTarget(name: "toml-test-decoder", dependencies: ["TOML"]),
        .executableTarget(name: "toml-test-encoder", dependencies: ["TOML"]),
        .executableTarget(name: "toml-bench", dependencies: ["TOML"]),
        .testTarget(
            name: "TOMLTests",
            dependencies: ["TOML"],
            resources: [.copy("Conformance/toml-test")]
        ),
    ]
)
