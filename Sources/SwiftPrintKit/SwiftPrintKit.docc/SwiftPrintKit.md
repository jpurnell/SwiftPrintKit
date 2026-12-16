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
   thing on a page.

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

### Measuring

The paginator never guesses how text lays out. It asks a ``PrintMeasuring``. The renderer supplies the real one; tests and
previews use ``FixedPrintMeasuring``.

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
