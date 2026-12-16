// swift-tools-version: 6.2
// legibility:description: Turn a document of tables, paragraphs and fixed pages into a page plan for any paper size: reflow, scale within a legibility floor, then paginate, and say what was done. Foundation only; the renderer is a separate target.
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
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.4.3"),
    ],
    targets: [
        // Foundation only: no UI, no CoreGraphics, so it builds on Linux. The SwiftUI renderer is a separate target
        // (`SwiftPrintKitRenderer`), deliberately not declared yet; see project/master_plan.md, "The renderer seam".
        .target(
            name: "SwiftPrintKit",
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
        .testTarget(
            name: "SwiftPrintKitTests",
            dependencies: ["SwiftPrintKit"],
            swiftSettings: [
                .enableUpcomingFeature("ApproachableConcurrency"),
            ]
        ),
    ]
)
