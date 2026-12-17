# ``SwiftPrintKit``

Plan the pages of a printed document for any paper size, and say exactly what was done to make it fit.

## Overview

SwiftPrintKit takes a ``PrintDocument`` (tables, paragraphs, key-value lists, callouts and fixed pages) and a ``PaperSize``
and returns a ``PrintPlan``: which block slices go on which page, at what scale, with which table columns. It is Foundation
only, so it builds on Linux. Drawing the plan to a PDF with SwiftUI is the job of the separate `SwiftPrintKitRenderer` product.

The ``Paginator`` follows one policy, in order:

1. **Reflow.** A table drops its lowest-priority columns until it fits the page width.
2. **Scale.** A block still too wide, or an unsplittable block still too tall, shrinks uniformly, never above 1 and never
   below a legibility floor (8 pt effective by default).
3. **Paginate.** What is too long flows. Tables split only between rows, with the header repeated. A heading is never the last
   thing on a page. A paragraph too tall for a page, even shrunk to the floor, is split into chunks (see below).

Nothing is truncated or dropped silently. What cannot be done throws a typed ``PrintError``; what was done is in the
``PrintReport``.

```swift
import SwiftPrintKit

let scores = PrintTable(
    id: "scores",
    columns: [PrintColumn(title: "Name", priority: .required), PrintColumn(title: "Note", priority: .low)],
    rows: [["Ada", "first"], ["Grace", "second"]])
let document = PrintDocument(
    title: "Report", sections: [PrintSection(id: "summary", title: "Summary", blocks: [.table(scores)])])

let paginator = Paginator(measuring: FixedPrintMeasuring())
let plan = try paginator.paginate(document, on: PaperSize.a4.landscape())
print(plan.report.pageCount)
```

### Long paragraphs

A paragraph is shrunk to fit one page when it can be, within the floor. When it cannot, the paginator splits it rather than
refuse it. Each chunk takes what the page has left. The cut is made at a sentence end when one is in reach and the chunk it
leaves fills at least half the room; otherwise at a word boundary; and only when a single word is longer than a line, inside
the word. A chunk is never shorter than two lines, and never leaves fewer than two behind, so a page does not begin or end with a
lone line of it.

A chunk is a ``PrintPlacement`` whose ``PrintPlacement/textRange`` is a range of Character offsets into the paragraph: put the
ranges end to end and you have the paragraph, with no character lost or repeated
(``PrintParagraphs/text(at:characters:)`` cuts the text). Every chunk after the first reserves
``PaginationOptions/continuationMarkerHeight`` points at its top (``PrintPlacement/continuationMarkerHeight``), where the
renderer draws a small "(continued)". The report says it happened: ``BlockReport/splitParagraphCount``,
``PrintReport/splitParagraphs``, and, for a hard-broken word, ``BlockReport/hardBrokenWordCount`` and
``PrintReport/blocksWithHardBrokenWords``. If not even one line (plus the marker) fits a page, it still throws
``PrintError/cannotFit(block:minimumScale:)``.

### Column tolerance

A table counts as fitting when its measured width is within a hundredth of a point of the content width, because a measurer that
stretches columns to the content width returns it only up to rounding. A table half a point or more too wide still drops
columns.

### Measuring

The paginator never guesses how text lays out. It asks a ``PrintMeasuring``. The renderer supplies the real one; tests and
previews use ``FixedPrintMeasuring``.

### Planning without blocking

``Paginator/paginate(_:on:progress:)`` is the asynchronous form of ``Paginator/paginate(_:on:)``. It returns the same plan but
checks for cancellation and yields after each block it measures, each block it places and each chunk of a split paragraph, and it
reports ``PrintProgress``. It runs on the caller's actor, so a measurer that must run on the main actor (the renderer's) is
called from the main actor. A cancelled plan throws `CancellationError` and returns nothing.

## Topics

### Paper
- ``PaperSize``
- ``PageOrientation``
- ``PageMargins``

### The document
- ``PrintDocument``
- ``PrintSection``
- ``PrintBlock``
- ``PrintHeading``
- ``PrintTable``
- ``PrintColumn``
- ``ColumnPriority``
- ``PrintParagraphs``
- ``PrintKeyValues``
- ``PrintKeyValue``
- ``PrintCallout``
- ``PrintSeverity``
- ``PrintFixedPage``
- ``FixedPageSplit``

### Laying it out
- ``Paginator``
- ``PrintProgress``
- ``PaginationOptions``
- ``PrintMeasuring``
- ``FixedPrintMeasuring``
- ``BlockPart``
- ``PrintSize``

### Readable on paper
- ``PrintColor``

### The result
- ``PrintPlan``
- ``PrintPage``
- ``PrintPlacement``
- ``PrintReport``
- ``BlockReport``
- ``PrintError``
