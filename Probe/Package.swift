// swift-tools-version: 6.2
// legibility:description: The fresh-process memory and time probe for SwiftPrintKit's renderer (on SwiftResourceMeter) and the test that asserts its declared budget. Test-only; a root package, never a dependency.
//
// This package is separate from the one in the parent directory on purpose, the way SwiftExtractionRules does it. The probe is an
// executable (SwiftPM publishes every executable target of a package as a product) and its test spawns a process through
// swift-process-kernel (SwiftPM resolves a manifest's test-only dependencies for every consumer). Neither belongs in a public
// library's manifest, so both live here, and the library is reached by path. Nothing depends on this package. Run it with:
//
//     scripts/run-probe.sh        (or: swift test -c release --package-path Probe)

import PackageDescription

let package = Package(
    name: "PrintProbe",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        .package(name: "SwiftPrintKit", path: ".."),
        // The meter and the runner, at the released tag. The runner brings swift-process-kernel, so it is not declared here.
        .package(url: "https://github.com/jpurnell/SwiftResourceMeter.git", from: "1.0.0"),
    ],
    targets: [
        // The reference document the probe measures (the root package's tests do not depend on it).
        .target(
            name: "PrintProbeSupport",
            dependencies: [
                .product(name: "SwiftPrintKit", package: "SwiftPrintKit"),
                .product(name: "SwiftPrintKitRenderer", package: "SwiftPrintKit"),
            ],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        .executableTarget(
            name: "printkit-probe",
            dependencies: [
                "PrintProbeSupport",
                .product(name: "SwiftPrintKit", package: "SwiftPrintKit"),
                .product(name: "SwiftPrintKitRenderer", package: "SwiftPrintKit"),
                .product(name: "SwiftResourceMeter", package: "SwiftResourceMeter"),
            ],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
        // Launches the probe as a child process and asserts the budget.
        .testTarget(
            name: "PrintProbeTests",
            dependencies: [
                "printkit-probe",
                "PrintProbeSupport",
                .product(name: "SwiftResourceMeter", package: "SwiftResourceMeter"),
                .product(name: "SwiftResourceMeterRunner", package: "SwiftResourceMeter"),
            ],
            swiftSettings: [.enableUpcomingFeature("ApproachableConcurrency")]
        ),
    ]
)
