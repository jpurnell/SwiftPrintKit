// swift-tools-version: 6.2
// legibility:description: Turn a document of tables, paragraphs and fixed pages into a page plan for any paper size (reflow, scale within a legibility floor, then paginate, and say what was done), and render the plan to a vector PDF in memory with SwiftUI on Apple platforms. The planner is Foundation only; the renderer is a separate product.
//
// 6.2, not the local toolchain's default: a tools-version above a consumer's compiler is a
// resolution failure on the machine that matters.

import PackageDescription

let package = Package(
    name: "SwiftPrintKit",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
        .visionOS(.v1),
    ],
    products: [
        .library(
            name: "SwiftPrintKit",
            targets: ["SwiftPrintKit"]
        ),
        // SwiftUI, Apple platforms only. On Linux the module is empty, so a package that lists both products still builds.
        .library(
            name: "SwiftPrintKitRenderer",
            targets: ["SwiftPrintKitRenderer"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.4.3"),
        // Test targets only: the one place random generators come from (SplitMix64), so every stochastic test reproduces from
        // its seed. Neither product depends on it.
        .package(url: "https://github.com/jpurnell/SwiftDeterminism.git", from: "1.4.0"),
    ],
    targets: [
        // Foundation only: no UI, no CoreGraphics, so it builds on Linux. The SwiftUI renderer is a separate target
        // (`SwiftPrintKitRenderer`); see project/master_plan.md, "The renderer seam".
        .target(
            name: "SwiftPrintKit",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        // Everything in this target sits behind `#if canImport(SwiftUI)`, so it compiles to an empty module on Linux.
        .target(
            name: "SwiftPrintKitRenderer",
            dependencies: ["SwiftPrintKit"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        .testTarget(
            name: "SwiftPrintKitTests",
            dependencies: [
                "SwiftPrintKit",
                .product(name: "SwiftDeterminism", package: "SwiftDeterminism"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        .testTarget(
            name: "SwiftPrintKitRendererTests",
            dependencies: [
                "SwiftPrintKit",
                "SwiftPrintKitRenderer",
                .product(name: "SwiftDeterminism", package: "SwiftDeterminism"),
            ],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ]
)
