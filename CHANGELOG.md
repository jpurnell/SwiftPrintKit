# Changelog

All notable changes to this project are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.10.0] - 2026-12-17

Additive API; planned as 0.10.0. Prompted by the dashboard's Stack Map print adopting the design system. Images, figures and page
templates are not in this release (0.11 and 0.12: the dashboard needs the look first).

**Compatibility note.** `PrintBlock` gains three cases (`.cardGrid`, `.masthead`, `.group`). Source that only constructs blocks is
unaffected; an exhaustive `switch` over `PrintBlock` needs the new cases (as it will for any later block). Plans and drawings for
documents that use none of the new blocks are unchanged.

### Added
- Blocks: `PrintCardGrid` / `PrintCard` / `PrintCardColumns` / `PrintCardFallback` (cards in columns by paper class and width, whole
  rows only, reading order, fallback to one column or a table), `PrintMasthead` / `PrintMastheadFact`, `PrintGroup` (kept whole on one
  page when it fits one; `PrintReport.splitGroups` names those that cannot), `keepWithNext` on `PrintParagraphs` and `PrintKeyValues`.
- Status: `PrintTone`, `PrintChip`, `PrintMarker`, `PrintMarkerShape` (one shape per tone, vector), `PrintCellStyle`, `PrintCellAddress`,
  `PrintTable.cellStyles`, `PrintKeyValue.chipTone`, `PrintTable.keeping(columns:)`.
- Style values (core, Foundation only): `PaperClass` and `PaperSize.paperClass`, `PrintTypeface`, `PrintMetrics`, `PrintPalette`
  (`findings()`, `ensuringContrast()`, `grayscale()`), `PrintColor.grayscale()`.
- Renderer: `PrintStyle(metrics:palette:)`, `PrintStyle.label` (`PrintLabelStyle`), `.headingRules` (`PrintHeadingRules`,
  `PrintHeadingRule`: weight, ink and place per heading level), `.rules` (`PrintRuleWeights`), `.headingSizes`, `.titleSize`,
  `.smallestContentSize`; `PrintInk` gains `emphasis`, `positive`, `negative`, `caution` and `init(palette:)`.
- Report: `BlockReport.cardColumns`, `.usedTableFallback`, `.groupID`; `PrintReport.cardGrids`, `.splitGroups`;
  `PrintPlacement.memberIndex`, `.cardColumns`, `.isTableFallback`.
- `FixedPrintMeasuring` measures the new blocks (`cardChrome`, `mastheadHeight`).
- Product `SwiftPrintKitDesignTokens` (depends on DesignTokens 1.2.0 and the kit; core and renderer stay free of it):
  `PrintPalette(tokens:mode:)`, `PrintMetrics(tokens:paper:)`, `PaperSize.applyingMargins(of:)` and, on Apple platforms,
  `PrintStyle(tokens:paper:mode:)`.
- Probe document `styled-cards` (17 pages on Letter) and the budget `printkit.styled-cards`.

### Changed
- `PDFExporter(style:)` takes the paginator's nominal type size from `PrintStyle.smallestContentSize` (the body, or the label role if
  smaller), so no label is scaled below 8 pt. For a style with no label role this is the body size, as before.
- A key-value pair's value, a table header and a table cell are drawn by the styled views when the style asks for them; with
  `PrintStyle.standard` they are drawn as in 0.9.

### Fixed
- Half-point rules (the hairline under each table row, 0.5 pt) were not drawn at all under some rows, because a frame of half a point is
  rounded to the pixel grid. Rules are now drawn on the bottom edge of a frame at least one point tall; measured heights are unchanged.

### Tests
- Core 84 to 119, DesignTokens adapter 11 (all 16 shipped themes, colour and grayscale, every paper class), renderer 40 to 52.

## [0.9.2] - 2026-12-17

Additive only. Prompted by the dashboard Stack Map export freezing the UI on the main actor.

### Added
- `PDFExporter.export(_:paper:attributes:progress:) async throws -> PrintedDocument` (`@MainActor`): the same export, cut into
  turns. It suspends after each block is measured and after each page is drawn, checks for cancellation at every suspension, and
  reports progress on the main actor. Cancelling throws `CancellationError` (not a new `PrintError` case, which would break
  consumers' exhaustive switches) and never returns bytes. Result identical to the synchronous call. The synchronous overload is
  unchanged and not deprecated.
- `Paginator.paginate(_:on:progress:) async throws -> PrintPlan` (core, Foundation only, Linux): the planner with the same
  checkpoints, also between the chunks of a split paragraph. Runs on the caller's actor.
- `PrintProgress` (`Sendable`, `Hashable`): `phase` (`.planning`, `.rendering`), `blocksPlanned`, `blockCount`, `pagesDone`,
  `pageCount` (`nil` until planned) and `fraction` (0 to 1, never decreasing over an export).
- Probe document `stack-map` (105 packages, 19 findings, 36 gaps, 17 pages on Letter) and the budget `printkit.stack-map-105` in
  `resource-budget.json` (cpuTime ratio and peak memory, release and debug).

### Changed (same output)
- `ParagraphChunker` brackets the longest fitting prefix from an estimate and a line-sized gallop instead of bisecting
  `0..<count`, and the lone-line check measures a 600 character look-ahead before the whole remainder. Same cuts, fewer and
  shorter layouts: the 20,000 character fixture takes 137 instead of 184 chunk measurements on A5 (59 instead of 77 on Letter).
- `SwiftUIPrintMeasuring` caches each column's widest cell per (table id, row count, title) when titles are unique, so a table that
  drops a column does not lay out every surviving cell again.
- Tests: core 75 to 84 (plan regression against v0.9.1, async equals sync, suspension points, cancellation, progress), renderer
  30 to 40 (async export, cancellation mid-draw and mid-plan, progress, a responsiveness test, the column cache).

## [0.9.1] - 2026-12-17


Two fixes found by the quality-gate-dashboard Stack Map export, adopter 1.

### Fixed
- `Paginator`: a table is no longer stripped of a column by rounding. The measurer stretches columns to the content width, so a
  table that fits measured about 1e-13 over it, and `planTable` dropped Platforms on A4 landscape and A3 landscape while keeping
  it on Letter landscape. A width within `Paginator.widthTolerance` (0.01 pt) of the content width now fits, for the reflow loop
  and for the scale (which no longer reports a scale of 0.9999999999999 for a table that fits). A table half a point or more too
  wide still drops columns.
- A paragraph taller than a page, even at the floor scale, no longer throws `cannotFit`: it is split (below). A paragraph that
  fits one page, or scales to fit within the floor, behaves exactly as before.

### Added
- Paragraph splitting. Chunks break at sentence ends (when the chunk fills at least half the room), then at word boundaries, and
  inside a word only when one word is longer than a line. A chunk is never fewer than two lines, and never leaves fewer than two
  behind. Nothing is lost, repeated or truncated. `cannotFit` still throws when not even one line (plus the marker) fits a page.
  A heading before a split paragraph shares the page with its first chunk; the isolated-heading rule is unchanged.
- `PrintPlacement.textRange: Range<Int>?` (Character offsets into the paragraph), `PrintPlacement.continuationMarkerHeight`,
  `PrintPlacement.endsMidWord`, `PrintPlacement.continuesParagraph`, `PrintParagraphs.text(at:characters:)`,
  `PaginationOptions.continuationMarkerHeight` (default 12 pt), `BlockReport.splitParagraphCount`,
  `BlockReport.hardBrokenWordCount`, `PrintReport.splitParagraphs`, `PrintReport.blocksWithHardBrokenWords`. All additive; every
  new field has a default.
- Renderer: a later chunk of a split paragraph begins with a small italic "(continued)" in the band the plan reserved, so it
  costs the page exactly what was planned. `SwiftUIPrintMeasuring` keys a one-paragraph block by its text, so two pieces of one
  paragraph never share a cached height.
- Tests: core 58 to 75 (column tolerance on every paper; 3,000 and 20,000 characters on A5, Letter and A3 reassembled exactly;
  sentence and word boundaries; hard break; two-line minimum; seeded property over 150 documents), renderer 27 to 30 (a
  3,000-character paragraph exported to A5: every word in order, page count equal to the report's, marker on every later page).
  Mutation-checked: advancing the cut one character too far fails both suites.

### Changed
- The test that used a 2,000 pt paragraph to stand for "cannot fit" uses a callout (a paragraph can now be split).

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

[Unreleased]: https://github.com/jpurnell/SwiftPrintKit/compare/v0.10.0...HEAD
[0.10.0]: https://github.com/jpurnell/SwiftPrintKit/compare/v0.9.2...v0.10.0
[0.9.2]: https://github.com/jpurnell/SwiftPrintKit/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/jpurnell/SwiftPrintKit/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/jpurnell/SwiftPrintKit/releases/tag/v0.9.0
