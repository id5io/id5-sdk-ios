// swift-tools-version: 6.2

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

let prebidMobile: Target.Dependency = .product(
    name: "PrebidMobile",
    package: "prebid-mobile-ios",
    condition: .when(platforms: [.iOS], traits: ["Prebid"])
)
// ID5_SDK_PREBID_TRAIT in the environment enables the Prebid trait by default, for running the adapter tests.
let defaultTraits: Set<String> = Context.environment["ID5_SDK_PREBID_TRAIT"] == nil ? [] : ["Prebid"]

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
        .library(
            name: "ID5SDKPrebidAdapter",
            targets: ["ID5SDKPrebidAdapter"]
        ),
    ],
    traits: [
        .trait(
            name: "Prebid",
            description: "Builds ID5SDKPrebidAdapter against Prebid Mobile."
        ),
        .default(enabledTraits: defaultTraits),
    ],
    dependencies: platformPackages + [
        .package(url: "https://github.com/prebid/prebid-mobile-ios.git", from: "3.5.0"),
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
        .target(
            name: "ID5SDKPrebidAdapter",
            dependencies: [
                "ID5SDKCore",
                prebidMobile,
            ]
        ),
        .testTarget(
            name: "ID5SDKCoreTests",
            dependencies: ["ID5SDKCore", "TestHelpers"]
        ),
        .testTarget(
            name: "ID5SDKPrebidAdapterTests",
            dependencies: [
                "ID5SDKPrebidAdapter",
                prebidMobile,
            ]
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
    ],
    swiftLanguageModes: [.v5]
)
