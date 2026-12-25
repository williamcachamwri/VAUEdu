// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "VAUEdu",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "VAUCore", targets: ["VAUCore"]),
        .library(name: "VAUCrypto", targets: ["VAUCrypto"]),
        .library(name: "VAUStorage", targets: ["VAUStorage"]),
        .library(name: "VAUNetworking", targets: ["VAUNetworking"]),
        .library(name: "VAUMapEngine", targets: ["VAUMapEngine"]),
        .library(name: "VAUDesignSystem", targets: ["VAUDesignSystem"]),
        .library(name: "VAUFeatures", targets: ["VAUFeatures"]),
    ],
    targets: [
        .target(
            name: "VAUCore"
        ),
        .target(
            name: "VAUCrypto",
            dependencies: ["VAUCore"]
        ),
        .target(
            name: "VAUStorage",
            dependencies: ["VAUCore"]
        ),
        .target(
            name: "VAUNetworking",
            dependencies: ["VAUCore", "VAUCrypto", "VAUStorage"],
            resources: [
                .process("Resources/captcha_lite.bin"),
            ]
        ),
        .target(
            name: "VAUMapEngine",
            dependencies: ["VAUCore"]
        ),
        .target(
            name: "VAUDesignSystem",
            dependencies: ["VAUCore"],
            resources: [
                .process("Resources"),
            ],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        .target(
            name: "VAUFeatures",
            dependencies: [
                "VAUCore",
                "VAUCrypto",
                "VAUStorage",
                "VAUNetworking",
                "VAUMapEngine",
                "VAUDesignSystem",
            ],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        .testTarget(
            name: "VAUCoreTests",
            dependencies: ["VAUCore"]
        ),
        .testTarget(
            name: "VAUCryptoTests",
            dependencies: ["VAUCrypto", "VAUCore"]
        ),
        .testTarget(
            name: "VAUStorageTests",
            dependencies: ["VAUStorage", "VAUCore"]
        ),
        .testTarget(
            name: "VAUNetworkingTests",
            dependencies: ["VAUNetworking", "VAUCore", "VAUCrypto", "VAUStorage"]
        ),
        .testTarget(
            name: "VAUMapEngineTests",
            dependencies: ["VAUMapEngine", "VAUCore"]
        ),
        .testTarget(
            name: "VAUDesignSystemTests",
            dependencies: ["VAUDesignSystem", "VAUCore"]
        ),
        .testTarget(
            name: "VAUFeaturesTests",
            dependencies: [
                "VAUFeatures",
                "VAUCore",
                "VAUCrypto",
                "VAUStorage",
                "VAUNetworking",
                "VAUMapEngine",
                "VAUDesignSystem",
            ]
        ),
    ]
)
