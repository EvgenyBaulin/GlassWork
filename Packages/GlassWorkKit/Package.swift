// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GlassWorkKit",
    defaultLocalization: "en",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "GlassWorkCore", targets: ["GlassWorkCore"]),
        .library(name: "GlassWorkUI", targets: ["GlassWorkUI"]),
        .library(name: "NetGuardCore", targets: ["NetGuardCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/pointfreeco/swift-snapshot-testing", from: "1.19.7"),
    ],
    targets: [
        .target(name: "GlassWorkCore", dependencies: ["NetGuardCore"]),
        // Network protection: shared by the app and its network filter extension, so it has no dependencies.
        .target(name: "NetGuardCore"),
        .target(
            name: "GlassWorkUI",
            dependencies: ["GlassWorkCore", "NetGuardCore"],
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "GlassWorkCoreTests",
            dependencies: ["GlassWorkCore", "NetGuardCore"],
            resources: [.copy("Fixtures"), .copy("AIUsage/AIUsageFixtures")]
        ),
        .testTarget(name: "NetGuardCoreTests", dependencies: ["NetGuardCore"], resources: [.copy("Fixtures")]),
        .testTarget(
            name: "GlassWorkUITests",
            dependencies: [
                "GlassWorkUI",
                .product(name: "SnapshotTesting", package: "swift-snapshot-testing"),
            ],
            exclude: ["__Snapshots__", "AIUsage/__Snapshots__"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
