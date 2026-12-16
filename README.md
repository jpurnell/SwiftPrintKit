# SwiftPrintKit

Plan the pages of a printed document for **any paper size**, and say exactly what was done to make it fit.

Hand it a `PrintDocument` (tables, paragraphs, key-value lists, callouts, fixed pages) and a `PaperSize`; get back a
`PrintPlan`: which slice of which block goes on which page, at what scale, with which table columns. Foundation only, no UI,
so the core builds on Linux as well as Apple platforms. Drawing the plan (a PDF through SwiftUI's `ImageRenderer`) is a
separate renderer target, not part of this product.

**Status:** the core is built and tested locally; not yet published or tagged. See `CHANGELOG.md`.

## The policy

For every block, in this order:

1. **Reflow.** A table drops its lowest-priority columns until it fits the page's content width. Each column declares a
   priority (`.required` is never dropped; ties drop the rightmost). The report names what was dropped.
2. **Scale.** A block still too wide, or an unsplittable block (callout, fixed page) still too tall, shrinks uniformly: never
   above 1, never below a legibility floor (8 pt effective by default, a parameter).
3. **Paginate.** What is too long flows. Tables split only between rows, with the header repeated on every page; prose between
   paragraphs; key-value lists between pairs; a fixed page only along the segments it declares.

Also: a heading is never the last thing on a page; a block that can neither fit nor split throws
`PrintError.cannotFit(block:minimumScale:)`; the page ceiling (default 60) throws `PrintError.tooManyPages(limit:)`. Nothing
is truncated or dropped silently, and a failure is a typed error, never an empty file.

## Quick start

```swift
import SwiftPrintKit

let scores = PrintTable(
    id: "scores",
    columns: [PrintColumn(title: "Name", priority: .required), PrintColumn(title: "Note", priority: .low)],
    rows: [["Ada", "first"], ["Grace", "second"]])
let document = PrintDocument(
    title: "Report", sections: [PrintSection(id: "summary", title: "Summary", blocks: [.table(scores)])])

let paginator = Paginator(measuring: FixedPrintMeasuring())   // the renderer supplies the real measurer
let plan = try paginator.paginate(document, on: PaperSize.a4.landscape())
print(plan.report.pageCount, plan.report.blocksWithDroppedColumns.map(\.blockID))
```

## Measuring

The paginator never guesses how text lays out. It asks a `PrintMeasuring` ("how big is this part of this block at this
width"). The renderer will implement it with SwiftUI; `FixedPrintMeasuring` is the deterministic implementation the tests use.

## Requirements

Swift 6.2 or later; macOS 14, iOS 17, visionOS 1, or Linux.
