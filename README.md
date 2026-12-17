# SwiftPrintKit

Plan the pages of a printed document for **any paper size**, say exactly what was done to make it fit, and draw it to a
vector PDF.

Hand it a `PrintDocument` (tables, paragraphs, key-value lists, callouts, fixed pages) and a `PaperSize`; get back a
`PrintPlan`: which slice of which block goes on which page, at what scale, with which table columns. Two products:

| Product | What | Platforms |
|---|---|---|
| `SwiftPrintKit` | The document model, `PaperSize`, the `Paginator`, `PrintError`, the `PrintReport`, and the readable-on-paper colour rule. Foundation only. | macOS, iOS, visionOS, **Linux** |
| `SwiftPrintKitRenderer` | `PDFExporter` (SwiftUI `ImageRenderer` into an in-memory PDF), the real `PrintMeasuring`, PDF attributes, a `Transferable` `PDFFile`, `PrintStyle`. | macOS 14, iOS 17, visionOS 1 (an empty module elsewhere) |

**Status:** both products are built and tested locally (macOS, iPhone, iPad and visionOS simulators for the renderer; Linux for
the core). Tagged `v0.9.0`, pre-1.0 (the API may still change until 1.0.0); `v0.9.1` adds paragraph splitting and the column
tolerance. See `CHANGELOG.md`.

## The policy

For every block, in this order:

1. **Reflow.** A table drops its lowest-priority columns until it fits the page's content width. Each column declares a
   priority (`.required` is never dropped; ties drop the rightmost). The report names what was dropped.
2. **Scale.** A block still too wide, or an unsplittable block (callout, fixed page) still too tall, shrinks uniformly: never
   above 1, never below a legibility floor (8 pt effective by default, a parameter).
3. **Paginate.** What is too long flows. Tables split only between rows, with the header repeated on every page; prose between
   paragraphs (and a single paragraph too tall for a page, between sentences, then words); key-value lists between pairs; a
   fixed page only along the segments it declares.

A paragraph taller than a page, even at the floor, is **split, not refused**: chunks break at sentence ends, then word
boundaries, and only inside a word that is itself longer than a line (reported). Never fewer than two lines at either end of a
chunk, nothing lost or repeated (`PrintPlacement.textRange`), and each later chunk carries a small "(continued)" the renderer
draws in a height the plan reserved. `PrintReport.splitParagraphs` says it happened.

Also: a heading is never the last thing on a page, unless the block after it needs a whole page by itself, in which case the
heading sits alone on a page and the block takes the next (`PrintReport.isolatedHeadings` says so); a block that can neither fit nor split throws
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
width"). `SwiftUIPrintMeasuring` (in the renderer) lays out the very view that will draw the block, offscreen, and reads its
size; `FixedPrintMeasuring` is the deterministic implementation the paginator's tests use.

## Rendering a PDF

```swift
import SwiftPrintKit
import SwiftPrintKitRenderer

let exporter = PDFExporter()                                  // PrintStyle.standard; a style is a small value, no token package
let printed = try exporter.export(
    document, paper: .a4.landscape(),
    attributes: PDFAttributes(subject: "Weekly scan", keywords: ["stack map"], creator: "My App"))

printed.data                                  // the PDF bytes, built in memory, never empty
printed.report.pageCount                      // what was done: pages, scale per block, columns dropped
ShareLink(item: PDFFile(printed, fileName: "Stack Map.pdf"), preview: SharePreview("Stack Map"))
```

What the renderer guarantees, each one tested:

- **One PDF page per planned page**, each with the paper's media box (Letter, A4, A5, Tabloid, any size; portrait and
  landscape). Text is real, selectable text (`PDFKit` finds it) and Charts in a fixed page stay vector: no image XObjects.
- **A paragraph longer than a page is split and every word of it is in the PDF, once, in order**, with "(continued)" at the top
  of each later page of it.
- **Every row of a 200 row table appears exactly once** across pages, with its header repeated on each page of it.
- **A fixed page scales to fit, within the floor.** One that would need less throws `cannotFit`; nothing is truncated.
- **Columns dropped are said twice:** in the `PrintReport`, and on the page, in a note after the table (turn off with
  `notesDroppedColumns: false`).
- **Never an empty file.** An empty document, an unusable paper or style, too many pages, a block that cannot fit, or a drawing
  that did not make the planned pages all throw a `PrintError`; the output is read back before it is returned. `PDFFile`
  (the `Transferable`) throws on empty data instead of sharing it.
- **Status is a word.** A callout prints Note, Warning or Problem; colour is never the only signal. A page is always the light
  appearance on white, and text over a fill passes 4.5 to 1 (`PrintColor.readableText(on:)`).

Fixed pages are SwiftUI views you supply: `PrintFixedPage.swiftUI(id:_:)` with a `PrintViewPayload`. Keep print views to plain
stacks, text, shapes and Charts; `ScrollView`, `List` and `Table` do not render offscreen. Nothing is written to a path, and
nothing goes through iCloud.

## The design system on paper

Print can share the screen's Swiss look. Beyond tables and prose, a document can hold a masthead, a grid of cards (a heavy ink rule, a
label, an outlined status chip, a title, a description and a footer) that reflows two, three or four columns by paper class, status
chips and tinted cells with a marker shape of their own per tone, key-values whose keys are small tracked capitals, and groups that are
kept whole on a page. Every status prints as a word, so a grayscale printout loses nothing; every pair of inks holds its contrast
(7 to 1 for body text, 4.5 to 1 for the rest, on white paper, in colour and in grayscale); no type is below 8 pt.

The `SwiftPrintKitDesignTokens` product reads [DesignTokens](https://github.com/jpurnell/DesignTokens) 1.2.0's print tokens and fills
in the kit's plain values (`PrintMetrics`, `PrintPalette`) and, on Apple platforms, the renderer's `PrintStyle`. The core and renderer
products do not depend on DesignTokens.

```swift
import DesignTokens
import SwiftPrintKit
import SwiftPrintKitDesignTokens
import SwiftPrintKitRenderer

@MainActor func render(_ document: PrintDocument) throws -> Data {
    let tokens = try PrintTokens.make(for: Theme.swiss)
    let paper = PaperSize.a4.applyingMargins(of: tokens)          // the margins the grid was laid out for
    let style = try PrintStyle(tokens: tokens, paper: paper)      // .grayscale for a black-and-white printer
    return try PDFExporter(style: style).export(document, paper: paper).data
}
```

The legibility floor is taken against the smallest type a style sets in content (the label role as well as the body), so with the
Swiss tokens (8 pt labels) a table is never scaled at all: it drops columns by priority and, if its required columns still do not fit,
`cannotFit` is thrown. A document that uses none of these blocks plans and draws exactly as in 0.9.

## Keeping the UI responsive

`PDFExporter.export` is `@MainActor`, because SwiftUI's `ImageRenderer` and its layout are, and the synchronous call holds the main
actor until the last page is drawn (about 0.4 s of CPU for a 105 package Stack Map, several times that in a debug build or on a
busy machine). The work cannot move off the main actor; it can stop monopolising it. The async overload cuts it into turns:

```swift
let task = Task { @MainActor in
    try await PDFExporter().export(document, paper: .a4, progress: { progress in
        bar = progress.fraction                  // 0...1, never goes backwards; progress.phase is .planning, then .rendering
    })
}
// later, when the user dismisses the sheet:
task.cancel()                                    // the call throws CancellationError and returns no bytes
```

It suspends (`Task.yield()`) after each block is measured and after each page is drawn, and checks for cancellation at each
suspension, so input and animation run in between. The longest freeze left is one block's measurement or one page's drawing. The
result is identical to the synchronous call (same plan, same report, same text); the synchronous overload is unchanged and not
deprecated. The planner has the same shape for code that plans without drawing: `Paginator.paginate(_:on:progress:) async`
(Foundation only, runs on the caller's actor, builds on Linux).

## Testing

```bash
swift test                          # macOS: the planner and the renderer; also what Linux runs (the renderer tests compile out)
scripts/run-hosted-tests.sh         # iPhone, iPad and visionOS simulators, through a generated host app (needs xcodegen)
scripts/run-probe.sh                # memory and time of a 12 page report, a 105 package Stack Map and a styled card-and-chip document in a fresh process (SwiftResourceMeter), release and debug
```

Unhosted `swift test` on an iOS simulator hangs, which is why the iOS and visionOS runs are hosted. The resource budget is
declared in `resource-budget.json` (ceilings chosen after measuring: a 12 page export in a fresh process grew peak memory by about
39 MB on macOS arm64 and took about 0.55 s). That is a first export, which includes loading SwiftUI; what an export costs in an app
that already has it loaded, and how much of the 39 MB is the framework, have not been measured.

## Requirements

Swift 6.2 or later; macOS 14, iOS 17, visionOS 1 (both products), or Linux (the core only). The tests depend on
[SwiftDeterminism](https://github.com/jpurnell/SwiftDeterminism) for their seeded generators; neither product does.
