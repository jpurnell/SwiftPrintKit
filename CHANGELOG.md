# Changelog

All notable changes to this project are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- The `SwiftPrintKit` core (Foundation only): `PaperSize` (any size in points; Letter, Legal, Tabloid, A3, A4, A5 presets;
  orientation; margins), `PrintDocument` / `PrintSection` / `PrintBlock` (heading, table with per-column priority, paragraphs,
  key-value pairs, callout, fixed page with a declared split policy), `PrintError`, `PrintMeasuring` with the deterministic
  `FixedPrintMeasuring`, `Paginator`, and the `PrintPlan` / `PrintReport` it returns.
- The three-step policy: reflow (columns drop by priority, reported), scale within a legibility floor (never above 1), paginate
  (tables split between rows with the header repeated; a heading is never last on a page; typed `cannotFit` and `tooManyPages`).
