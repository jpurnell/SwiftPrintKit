# Changelog

All notable changes to this project are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.9.0] - 2026-12-16

First tagged release, pre-1.0: the API is complete and tested, and 1.0.0 waits for the quality-gate-dashboard Stack Map to
adopt it as adopter 1. Until 1.0.0 the public API may still change.

### Changed
- `Paginator`: a heading is still never the last thing on a page when its block can share a page with it. When the heading and
  the block after it cannot share any page (a titled section whose first block needs a whole page, or a table whose heading,
  header and first row cannot fit together), the heading now sits alone on a page and the block takes the next, instead of
  throwing `cannotFit`. A block that cannot fit even alone still throws. Reported in the new `BlockReport.isolatedHeading` and
  `PrintReport.isolatedHeadings`. Nothing is truncated or shrunk below the floor.

### Added (renderer)
- `SwiftPrintKitRenderer`, a second product (SwiftUI; macOS 14, iOS 17, visionOS 1; an empty module on Linux):
  - `PDFExporter`: a `PrintDocument` and a `PaperSize` to PDF `Data`, in memory, one page per planned page, returning a
    `PrintedDocument` (the bytes and the `PrintReport`). The output is read back (page count, media box) before it is returned.
    A note after a table that lost columns says which (`notesDroppedColumns`, on by default).
  - `SwiftUIPrintMeasuring`: the real `PrintMeasuring`, from `ImageRenderer`'s render closure and a `Layout` probe; never a
    hosting view's `sizeThatFits`.
  - `PDFAttributes` (title, subject, author, creator, keywords), all parameters; nothing is hard-coded.
  - `PDFFile`, a `Transferable` that throws on empty or non-PDF data instead of sharing it.
  - `PrintStyle` / `PrintInk` / `PrintFontDesign`: fonts, ink and spacing as a small value, no design-token dependency.
  - `PrintViewPayload` and `PrintFixedPage.swiftUI(id:_:)`: SwiftUI content for a fixed page, optionally in segments.
  - The print page: adaptive widths (columns drop, key-value pairs stack, fixed pages scale), header (title, subtitle) and footer
    ("Page n of N") in the margins, always the light appearance.
- Core additions the renderer needed (all additive): `PrintDocument.subtitle`, `PrintCallout.severity` and `PrintSeverity`
  (a callout prints its severity as a word), `PrintError.renderFailed(_:)`, and `PrintColor`, the readable-on-paper rule (black
  or white text over any fill reaches at least 4.58 to 1; a preferred ink is kept only if it reaches 4.5), lifted in spirit
  from WineTaster's `HeatMapScale.printedText`.
- Tests: 26 renderer tests on macOS, iPhone, iPad and visionOS (hosted, `scripts/run-hosted-tests.sh`): page count and media box
  on Letter, A4, A5 and Tabloid in both orientations, selectable text, a 240 row table with every row once and the header
  repeated, scale within the floor and `cannotFit`, segment flow, column drop, no image XObjects (with a positive control), a
  Charts view, attributes, always-light, status words, measurement against the PDF's own text bounds, the `Transferable`, and
  seeded random documents. Seeded generators now come from SwiftDeterminism (test targets only); the hand-rolled one in the
  core's tests is gone.
- `resource-budget.json` and `Probe/` (the nested probe package, `scripts/run-probe.sh`): one 12 page export, measured in a fresh
  process with SwiftResourceMeter on macOS arm64: peak growth 39.3 to 39.6 MB (release and debug), 0.51 to 0.57 s CPU. Ceilings
  (60 MB, CPU ratio 16 release and 130 debug) were chosen after measuring, about 1.5 times the least run.

### Added (core)
- The `SwiftPrintKit` core (Foundation only): `PaperSize` (any size in points; Letter, Legal, Tabloid, A3, A4, A5 presets;
  orientation; margins), `PrintDocument` / `PrintSection` / `PrintBlock` (heading, table with per-column priority, paragraphs,
  key-value pairs, callout, fixed page with a declared split policy), `PrintError`, `PrintMeasuring` with the deterministic
  `FixedPrintMeasuring`, `Paginator`, and the `PrintPlan` / `PrintReport` it returns.
- The three-step policy: reflow (columns drop by priority, reported), scale within a legibility floor (never above 1), paginate
  (tables split between rows with the header repeated; a heading is never last on a page; typed `cannotFit` and `tooManyPages`).

[Unreleased]: https://github.com/jpurnell/SwiftPrintKit/compare/v0.9.0...HEAD
[0.9.0]: https://github.com/jpurnell/SwiftPrintKit/releases/tag/v0.9.0
