# ``SwiftPrintKitRenderer``

Draw a `PrintDocument` to a multi-page, vector PDF in memory, on macOS, iOS and visionOS.

## Overview

``PDFExporter`` plans the pages with `Paginator` (reflow, then scale within a legibility floor, then
paginate) and draws each planned page with SwiftUI's `ImageRenderer` into one PDF context. The text is real, selectable text
and Charts stay vector. The file is built in memory: it never touches a path, so there is no iCloud container to be unavailable.

Every failure is a `PrintError`. There is no path that returns an empty file: an empty document, a block that
cannot fit, too many pages, an unusable paper, or a drawing that did not produce the planned pages all throw.

```swift
import SwiftPrintKit
import SwiftPrintKitRenderer

let table = PrintTable(
    id: "packages",
    columns: [PrintColumn(title: "Package", priority: .required), PrintColumn(title: "Status"), PrintColumn(title: "Notes", priority: .low)],
    rows: [["SwiftPrintKit", "Building", "Renderer in progress"]])
let document = PrintDocument(
    title: "Stack Map", subtitle: "Scanned Dec 16, 2026",
    sections: [PrintSection(id: "tools", title: "Tools", blocks: [.table(table)])])

let printed = try PDFExporter().export(
    document, paper: .a4.landscape(), attributes: PDFAttributes(subject: "Weekly scan", creator: "My App"))
print(printed.pageCount, printed.report.blocksWithDroppedColumns.map(\.blockID))
// printed.data is the PDF.
```

### What the renderer decides

- **The page is driven by its content width**, not its name: columns drop by priority when the width is short (and a note
  under the table says which, unless you turn it off), key-value pairs stack when it is narrow, and a fixed page scales to fit.
- **Scale is last and bounded.** Nothing is drawn below the legibility floor; what cannot fit throws
  `PrintError.cannotFit` instead of being shrunk or truncated.
- **A paragraph too long for a page is continued, not cut.** The paginator splits it into chunks (see `PrintPlacement.textRange`);
  the renderer draws each later chunk under a small italic "(continued)" in the band the plan reserved
  (`PaginationOptions.continuationMarkerHeight`), so a continued page is exactly as tall as planned.
- **Status is a word.** A callout prints "Note", "Warning" or "Problem" beside its text; colour is never the only signal.
- **Always light.** A page is drawn on paper white in the light appearance, and text over a fill uses
  `PrintColor.readableText(preferring:on:)`, so it passes 4.5 to 1 whatever inks you choose.

### Fixed pages

A view that must print as one piece (a tasting summary, a chart) goes in a `PrintFixedPage` made with
`swiftUI`. It is drawn at its ideal size, so give it a
`.frame(width:height:)`. Keep print views to plain stacks, text, shapes and Charts: `ScrollView`, `List` and `Table` do not
render offscreen.

### Measuring

``SwiftUIPrintMeasuring`` is the `PrintMeasuring` the exporter uses. It measures a block by laying out the very
view that draws it, offscreen, with `ImageRenderer`'s render closure or a `Layout` probe. It never asks a hosting view for
`sizeThatFits`, which is wrong for tables on iOS and visionOS.

### Keeping the UI responsive

``PDFExporter/export(_:paper:attributes:progress:)`` is the asynchronous export. SwiftUI's `ImageRenderer` must run on the main
actor, so the work stays there, but it is cut into turns: the call suspends after each block is measured and after each page is
drawn, so input and animation run in between. Cancelling the task throws `CancellationError` and never returns bytes. The result is
identical to ``PDFExporter/export(_:paper:attributes:)``, which is unchanged.

### Testing

macOS runs the tests under `swift test`. iOS and visionOS tests must be **hosted** in an app (unhosted `swift test` on an iOS
simulator hangs): `scripts/run-hosted-tests.sh` generates a host app and test bundle with xcodegen and runs them.

## Topics

### Exporting
- ``PDFExporter``
- ``PDFAttributes``
- ``PrintedDocument``
- ``PDFFile``

### Looking right
- ``PrintStyle``
- ``PrintInk``
- ``PrintFontDesign``
- ``PrintLabelStyle``
- ``PrintHeadingRules``
- ``PrintHeadingRule``
- ``PrintRulePlacement``
- ``PrintRuleInk``
- ``PrintRuleWeights``

### Fixed pages
- ``PrintViewPayload``

### Measuring
- ``SwiftUIPrintMeasuring``
