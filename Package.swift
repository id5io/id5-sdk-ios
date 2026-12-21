// swift-tools-version: 5.10

import PackageDescription

#if os(Linux)
let platformPackages: [Package.Dependency] = [
    // Stands in for CryptoKit.
    .package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"),
]
let platformCoreDependencies: [Target.Dependency] = [
    .product(name: "Crypto", package: "swift-crypto"),
]
#else
let platformPackages: [Package.Dependency] = []
let platformCoreDependencies: [Target.Dependency] = []
#endif

let package = Package(
    name: "ID5SDK",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v15),
        .macOS(.v12),
    ],
    products: [
        .library(
            name: "ID5SDKCore",
            targets: ["ID5SDKCore"]
        ),
    ],
    dependencies: platformPackages + [
        // Test-only: embedded HTTP server for integration tests (cross-platform).
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0"),
    ],
    targets: [
        .target(
            name: "ID5SDKCore",
            dependencies: platformCoreDependencies,
            resources: [
                .copy("PrivacyInfo.xcprivacy"),
            ]
        ),
        .testTarget(
            name: "ID5SDKCoreTests",
            dependencies: ["ID5SDKCore", "TestHelpers"]
        ),
        .testTarget(
            name: "IntegrationTests",
            dependencies: ["ID5SDKCore", "TestHelpers"]
        ),
        .target(
            name: "TestHelpers",
            dependencies: [
                "ID5SDKCore",
                .product(name: "Hummingbird", package: "hummingbird"),
            ],
            path: "Tests/TestHelpers"
        ),
    ]
)
