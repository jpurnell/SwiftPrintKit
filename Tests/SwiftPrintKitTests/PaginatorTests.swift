import Foundation
import SwiftDeterminism
import Testing
@testable import SwiftPrintKit

/// The numbers below are worked by hand from `FixedPrintMeasuring`'s defaults (heading 24, header 20, row 18, spacing 8) and
/// US Letter portrait (540 x 720 content). They are not read back from the code under test.
extension AllTests {
    @Suite("Paginator")
    struct PaginatorTests {
        // MARK: One page

        @Test("A small document fits on one page; placements stack with the block spacing between them")
        func onePage() throws {
            let document = Fixtures.document(
                .heading(PrintHeading(id: "h", text: "Title")),
                Fixtures.table("t", rows: 3))
            let plan = try Fixtures.paginator().paginate(document, on: .usLetter)
            #expect(plan.pages.count == 1)
            let placements = plan.pages[0].placements
            #expect(placements.map(\.blockID) == ["h", "t"])
            #expect(placements[0].y == 0)
            #expect(placements[0].height == 24)
            #expect(placements[1].y == 32)  // 24 + 8
            #expect(placements[1].height == 20 + 3 * 18)
            #expect(plan.pages[0].usedHeight == 32 + 74)
            #expect(plan.report.pageCount == 1)
        }

        @Test("A section title is placed as a heading, and startsNewPage begins a fresh page")
        func sections() throws {
            let document = PrintDocument(title: "D", sections: [
                PrintSection(id: "a", title: "Alpha", blocks: [Fixtures.table("t1", rows: 2)]),
                PrintSection(id: "b", title: "Beta", blocks: [Fixtures.table("t2", rows: 2)], startsNewPage: true),
            ])
            let plan = try Fixtures.paginator().paginate(document, on: .usLetter)
            #expect(plan.pages.count == 2)
            #expect(plan.pages[0].placements.map(\.blockID) == ["a#title", "t1"])
            #expect(plan.pages[1].placements.map(\.blockID) == ["b#title", "t2"])
            #expect(plan.report.blocks.map(\.blockID) == ["a#title", "t1", "b#title", "t2"])
        }

        // MARK: Tables split only between rows, with the header repeated

        @Test("38 rows fit one page exactly (20 + 38 x 18 = 704); 39 rows split 38 + 1, header repeated")
        func splitsBetweenRows() throws {
            let paginator = Fixtures.paginator()
            let fits = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 38)), on: .usLetter)
            #expect(fits.pages.count == 1)
            let split = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 39)), on: .usLetter)
            #expect(split.pages.count == 2)
            let pieces = Fixtures.placements(split, block: "t")
            #expect(pieces.map(\.elements) == [0..<38, 38..<39])
            #expect(pieces.map(\.includesHeader) == [true, true])
            #expect(pieces.map(\.isContinuation) == [false, true])
            #expect(pieces[1].height == 20 + 18)
            #expect(split.report.blocks.first?.pages == [1, 2])
            #expect(split.report.splitBlocks.count == 1)
        }

        @Test("A table starting low on a page moves whole to the next page rather than orphan its header")
        func noOrphanHeader() throws {
            // A 690 pt paragraph leaves 720 - 690 - 8 = 22: room for the 20 pt header, not for header + first row (38).
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [690]])
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"])), Fixtures.table("t", rows: 2))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["p"], ["t"]])
        }

        @Test("Every row appears exactly once, in order, on every paper, in both orientations")
        func everyRowOnce() throws {
            for paper in Fixtures.papers {
                let plan = try Fixtures.paginator().paginate(Fixtures.document(Fixtures.table("t", rows: 237)), on: paper)
                let pieces = Fixtures.placements(plan, block: "t")
                var next = 0
                for piece in pieces {
                    #expect(piece.elements.lowerBound == next, "\(paper.name) \(paper.orientation)")
                    #expect(piece.includesHeader)
                    next = piece.elements.upperBound
                }
                #expect(next == 237, "\(paper.name) \(paper.orientation)")
                for page in plan.pages { #expect(page.usedHeight <= paper.contentHeight + 1e-9) }
            }
        }

        @Test("Rows per page follow the content height of the paper (hand-computed for each)")
        func rowsPerPage() throws {
            // rows per page = floor((contentHeight - 20) / 18); the last page may hold fewer.
            let cases: [(PaperSize, Int)] = [
                (.usLetter.portrait(), 38),   // 700 / 18 = 38.9
                (.usLetter.landscape(), 28),  // 520 / 18 = 28.9
                (.a4.portrait(), 41),         // 749.89 / 18 = 41.66
                (.a4.landscape(), 27),        // 503.28 / 18 = 27.96
                (.a5.portrait(), 27),         // 503.28 / 18 = 27.96
                (.a5.landscape(), 18),        // 327.53 / 18 = 18.2
                (.tabloid.portrait(), 62),    // 1132 / 18 = 62.9
                (.tabloid.landscape(), 38),    // 700 / 18 = 38.9
            ]
            for (paper, perPage) in cases {
                // A 1 column table so no width logic interferes.
                let table = PrintTable(
                    id: "t", columns: [PrintColumn(title: "A", priority: .required, widthHint: 50)],
                    rows: Fixtures.rows(perPage * 2 + 1, columns: 1))
                let plan = try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: paper)
                let pieces = Fixtures.placements(plan, block: "t")
                #expect(pieces.map(\.elements.count) == [perPage, perPage, 1], "\(paper.name) \(paper.orientation)")
            }
        }

        // MARK: Empty and one-row tables

        @Test("An empty table places its header alone, drops nothing and says so")
        func emptyTable() throws {
            let plan = try Fixtures.paginator().paginate(Fixtures.document(Fixtures.table("t", rows: 0)), on: .a4)
            #expect(plan.pages.count == 1)
            let piece = try #require(plan.pages[0].placements.first)
            #expect(piece.elements == 0..<0)
            #expect(piece.includesHeader)
            #expect(piece.height == 20)
            #expect(plan.report.blocks.first?.droppedColumns == [])
        }

        @Test("A one-row table is a header and one row, on every paper")
        func oneRow() throws {
            for paper in Fixtures.papers {
                let plan = try Fixtures.paginator().paginate(Fixtures.document(Fixtures.table("t", rows: 1, columns: 2)), on: paper)
                #expect(plan.pages.count == 1, "\(paper.name)")
                #expect(plan.pages[0].placements[0].elements == 0..<1)
                #expect(plan.pages[0].placements[0].height == 38)
            }
        }

        // MARK: Reflow: columns drop by priority, and say so

        @Test("Columns drop lowest priority first and the report names them in drop order, per paper width")
        func columnsDrop() throws {
            // Six 100 pt columns. kept = floor(contentWidth / 100), at least the one required column.
            let cases: [(PaperSize, [String])] = [
                (.usLetter.portrait(), ["C5"]),                        // 540 -> 5 kept
                (.a5.portrait(), ["C5", "C4", "C3"]),                  // 347.53 -> 3 kept
                (.a4.portrait(), ["C5"]),                              // 523.28 -> 5 kept
                (.a4.landscape(), []),                                 // 769.89 -> all 6
                (.tabloid.landscape(), []),                            // 1152 -> all 6
                (.a5.landscape(), ["C5"]),                             // 595.28 - 72 = 523.28 -> 5 kept
            ]
            for (paper, expected) in cases {
                let expectedDropped = expected
                let plan = try Fixtures.paginator().paginate(Fixtures.document(Fixtures.table("t", rows: 5, columns: 6)), on: paper)
                #expect(plan.report.blocks.first?.droppedColumns == expectedDropped, "\(paper.name) \(paper.orientation)")
                let visible = try #require(plan.pages[0].placements.first?.visibleColumns)
                #expect(visible == Array(0..<(6 - expectedDropped.count)))
                #expect(plan.report.scaledBlocks.isEmpty)
            }
        }

        @Test("A required column is never dropped; when only required columns remain and they are too wide the table scales")
        func requiredColumnsScale() throws {
            let table = PrintTable(
                id: "t",
                columns: [
                    PrintColumn(title: "Name", priority: .required, widthHint: 400),
                    PrintColumn(title: "Rank", priority: .required, widthHint: 200),
                    PrintColumn(title: "Note", priority: .low, widthHint: 100),
                ],
                rows: [["a", "b", "c"]])
            // 700 wide -> drop Note (600) -> still > 540, scale 0.9 >= floor.
            let plan = try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: .usLetter)
            let report = try #require(plan.report.blocks.first)
            #expect(report.droppedColumns == ["Note"])
            #expect(abs(report.scale - 0.9) < 1e-9)
            #expect(plan.pages[0].placements[0].visibleColumns == [0, 1])
            #expect(abs(plan.pages[0].placements[0].height - 0.9 * 38) < 1e-9)
            #expect(plan.report.scaledBlocks.count == 1)
        }

        @Test("Equal priorities drop the rightmost first")
        func tieDropsRightmost() throws {
            let columns = ["A", "B", "C"].map { PrintColumn(title: $0, priority: .normal, widthHint: 200) }
            let table = PrintTable(id: "t", columns: columns, rows: [["1", "2", "3"]])
            let plan = try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: .usLetter)
            #expect(plan.report.blocks.first?.droppedColumns == ["C"])
        }

        @Test("Required columns that are too wide even at the floor throw cannotFit with the scale they would have needed")
        func requiredTooWide() {
            let table = PrintTable(
                id: "wide", columns: [PrintColumn(title: "A", priority: .required, widthHint: 1_000)], rows: [["x"]])
            let error = Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: .usLetter) }
            guard case .cannotFit(let block, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(block.contains("wide"))
            #expect(abs(scale - 0.54) < 1e-9)
        }

        // MARK: A row taller than a page

        @Test("A row too tall even at the floor throws cannotFit; the table is never truncated")
        func rowTallerThanPage() {
            // header 20 + row 2000 = 2020 against 720 -> 0.3564 < 0.7273.
            let measuring = FixedPrintMeasuring(elementHeights: ["t": [10, 2_000]])
            let error = Fixtures.failure {
                try Fixtures.paginator(measuring).paginate(Fixtures.document(Fixtures.table("t", rows: 2)), on: .usLetter)
            }
            guard case .cannotFit(let block, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(block.contains("t"))
            #expect(abs(scale - 720.0 / 2_020.0) < 1e-9)
            #expect(scale < Fixtures.floorScale)
        }

        @Test("A row taller than a page but within the floor scales the table to fit, and says so")
        func rowScales() throws {
            // header 20 + row 800 = 820 -> 720 / 820 = 0.878 >= 0.727
            let measuring = FixedPrintMeasuring(elementHeights: ["t": [800]])
            let plan = try Fixtures.paginator(measuring).paginate(Fixtures.document(Fixtures.table("t", rows: 1)), on: .usLetter)
            let report = try #require(plan.report.blocks.first)
            #expect(abs(report.scale - 720.0 / 820.0) < 1e-9)
            #expect(plan.pages.count == 1)
            #expect(plan.pages[0].placements[0].height <= 720 + 1e-9)
        }

        // MARK: Scale, within a floor

        @Test("A fixed page that fits is not scaled; one that is too wide scales down to fit")
        func fixedPageScales() throws {
            let measuring = FixedPrintMeasuring(wholeSizes: ["p": PrintSize(width: 600, height: 400)])
            let page = PrintBlock.fixedPage(PrintFixedPage(id: "p", payload: "payload"))
            let plan = try Fixtures.paginator(measuring).paginate(Fixtures.document(page), on: .usLetter)
            let report = try #require(plan.report.blocks.first)
            #expect(abs(report.scale - 0.9) < 1e-9)  // 540 / 600
            #expect(abs(plan.pages[0].placements[0].height - 360) < 1e-9)

            let unscaled = try Fixtures.paginator().paginate(
                Fixtures.document(.fixedPage(PrintFixedPage(id: "q", payload: 1))), on: .usLetter)  // 500 x 400 on 540 x 720
            #expect(unscaled.report.blocks.first?.scale == 1)
        }

        @Test("Never scaled up: a small page stays at 1")
        func neverUp() throws {
            let measuring = FixedPrintMeasuring(wholeSizes: ["p": PrintSize(width: 100, height: 100)])
            let plan = try Fixtures.paginator(measuring).paginate(
                Fixtures.document(.fixedPage(PrintFixedPage(id: "p", payload: 0))), on: .tabloid.landscape())
            #expect(plan.report.blocks.first?.scale == 1)
        }

        @Test("The floor: a fixed page that would need 0.694 on A5 portrait is refused, not shrunk")
        func floorRefuses() {
            // 500 x 400 on A5 portrait content 347.53 x 523.28 -> 0.6951 < 0.7273.
            let error = Fixtures.failure {
                try Fixtures.paginator().paginate(
                    Fixtures.document(.fixedPage(PrintFixedPage(id: "p", payload: 0))), on: PaperSize.a5.portrait())
            }
            guard case .cannotFit(_, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(abs(scale - 347.53 / 500) < 1e-9)
        }

        @Test("The floor is a parameter: the same page fits at 6 pt, and the scale used is reported")
        func floorParameter() throws {
            let options = PaginationOptions(minimumTypeSize: 6)
            let plan = try Fixtures.paginator(options: options).paginate(
                Fixtures.document(.fixedPage(PrintFixedPage(id: "p", payload: 0))), on: PaperSize.a5.portrait())
            let report = try #require(plan.report.blocks.first)
            #expect(abs(report.scale - 347.53 / 500) < 1e-9)
        }

        @Test("The floor honours a fixed page's own nominal type size: 16 pt text may shrink further than 11 pt text")
        func nominalOverride() throws {
            let page = PrintBlock.fixedPage(PrintFixedPage(id: "p", payload: 0, nominalTypeSize: 16))  // floor 0.5
            let plan = try Fixtures.paginator().paginate(Fixtures.document(page), on: PaperSize.a5.portrait())
            let report = try #require(plan.report.blocks.first)
            #expect(abs(report.scale - 347.53 / 500) < 1e-9)
        }

        @Test("An unsplittable callout taller than a page scales to fit within the floor, and is refused below it")
        func calloutScale() throws {
            let fits = FixedPrintMeasuring(wholeSizes: ["c": PrintSize(width: 540, height: 800)])
            let callout = PrintBlock.callout(PrintCallout(id: "c", text: "note"))
            let plan = try Fixtures.paginator(fits).paginate(Fixtures.document(callout), on: .usLetter)
            let report = try #require(plan.report.blocks.first)
            #expect(abs(report.scale - 0.9) < 1e-9)

            let tooTall = FixedPrintMeasuring(wholeSizes: ["c": PrintSize(width: 540, height: 1_200)])
            let error = Fixtures.failure { try Fixtures.paginator(tooTall).paginate(Fixtures.document(callout), on: .usLetter) }
            guard case .cannotFit(_, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(abs(scale - 0.6) < 1e-9)
        }

        // MARK: Paginate: a fixed page with a declared split

        @Test("A fixed page that cannot scale to fit but declares segments is split along them at the width scale")
        func fixedSegments() throws {
            // 500 x 2000, 4 segments of 500 each. Whole needs 0.36 (< floor); segments at scale 1 each fit (500 <= 720).
            let measuring = FixedPrintMeasuring(wholeSizes: ["p": PrintSize(width: 500, height: 2_000)])
            let page = PrintBlock.fixedPage(PrintFixedPage(id: "p", payload: 0, split: .segments(4)))
            let plan = try Fixtures.paginator(measuring).paginate(Fixtures.document(page), on: .usLetter)
            #expect(plan.pages.count == 4)  // 500 + 8 + 500 > 720
            #expect(Fixtures.placements(plan, block: "p").map(\.elements) == [0..<1, 1..<2, 2..<3, 3..<4])
            #expect(plan.report.blocks.first?.scale == 1)
        }

        @Test("A segment that is still too tall at the floor throws cannotFit")
        func segmentTooTall() {
            let measuring = FixedPrintMeasuring(wholeSizes: ["p": PrintSize(width: 500, height: 2_800)])
            let page = PrintBlock.fixedPage(PrintFixedPage(id: "p", payload: 0, split: .segments(2)))  // 1400 each
            let error = Fixtures.failure { try Fixtures.paginator(measuring).paginate(Fixtures.document(page), on: .usLetter) }
            guard case .cannotFit(_, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(abs(scale - 720.0 / 1_400.0) < 1e-9)
        }

        @Test("A fixed page that fits whole after scaling is not split even though it declares segments")
        func segmentsNotNeeded() throws {
            let page = PrintBlock.fixedPage(PrintFixedPage(id: "p", payload: 0, split: .segments(3)))
            let plan = try Fixtures.paginator().paginate(Fixtures.document(page), on: .usLetter)
            #expect(Fixtures.placements(plan, block: "p").map(\.elements) == [0..<1])
        }

        @Test("A fixed page that does not fit in the rest of the page moves whole to the next page")
        func fixedMovesWhole() throws {
            let measuring = FixedPrintMeasuring(elementHeights: ["t": [400]], wholeSizes: ["p": PrintSize(width: 500, height: 400)])
            let document = Fixtures.document(Fixtures.table("t", rows: 1), .fixedPage(PrintFixedPage(id: "p", payload: 0)))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["t"], ["p"]])
        }

        // MARK: Paragraphs and key-value lists

        @Test("Paragraphs split between paragraphs, key-value lists between pairs, never inside one")
        func proseSplits() throws {
            let paragraphs = (0..<10).map { _ in String(repeating: "x", count: 90) }  // 90 chars at 6 pt / 540 pt = 1 line
            let pairs = (0..<100).map { PrintKeyValue(key: "k\($0)", value: "v") }
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: paragraphs)),
                .keyValues(PrintKeyValues(id: "kv", pairs: pairs)))
            let plan = try Fixtures.paginator().paginate(document, on: .usLetter)
            // 10 paragraphs x 14 = 140; then 8 spacing; pairs of 16: (720 - 148) / 16 = 35.75 -> 35 on page 1.
            let kv = Fixtures.placements(plan, block: "kv")
            #expect(kv.first?.elements == 0..<35)
            #expect(kv.map(\.elements.count).reduce(0, +) == 100)
            #expect(kv.allSatisfy { !$0.includesHeader })
            #expect(Fixtures.placements(plan, block: "p").map(\.elements) == [0..<10])
        }

        @Test("An empty paragraphs block places nothing, and is still reported")
        func emptyParagraphs() throws {
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: [])), .callout(PrintCallout(id: "c", text: "x")))
            let plan = try Fixtures.paginator().paginate(document, on: .a4)
            #expect(Fixtures.placements(plan, block: "p").isEmpty)
            #expect(plan.report.blocks.map(\.blockID) == ["p", "c"])
            #expect(plan.report.blocks.first?.pages == [])
            #expect(plan.pages[0].placements[0].y == 0)
        }

        // MARK: A heading is never last on a page

        @Test("A heading that would end a page moves to the next page with the block it introduces")
        func headingMoves() throws {
            // 660 + 8 + 24 = 692 used with the heading; the table then needs 8 + 20 + 18 = 46 -> 738 > 720.
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [660]])
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"])),
                .heading(PrintHeading(id: "h", text: "Next")),
                Fixtures.table("t", rows: 3))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["p"], ["h", "t"]])
        }

        @Test("A heading stays where it is when the block it introduces can start on the same page")
        func headingStays() throws {
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [600]])  // 600 + 8 + 24 + 8 + 38 = 678 <= 720
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"])),
                .heading(PrintHeading(id: "h", text: "Next")),
                Fixtures.table("t", rows: 1))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.count == 1)
        }

        @Test("Consecutive headings move together")
        func headingChain() throws {
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [620]])
            // 620 + 8 + 24 = 652, + 8 + 24 = 684; the table needs 8 + 38 -> 730 > 720, so both headings go over.
            let document = Fixtures.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"])),
                .heading(PrintHeading(id: "h1", text: "A", level: 1)),
                .heading(PrintHeading(id: "h2", text: "B")),
                Fixtures.table("t", rows: 1))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["p"], ["h1", "h2", "t"]])
        }

        @Test("A heading whose next block cannot share any page with it sits alone on a page; the block takes the next")
        func headingAlone() throws {
            // The paragraph is 710 tall: heading 24 + 8 + 710 > 720 on any page, yet each fits alone.
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [710]])
            let document = Fixtures.document(
                .heading(PrintHeading(id: "h", text: "H")), .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"])))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["h"], ["p"]])
            #expect(plan.pages[1].placements[0].scale == 1)
            #expect(plan.report.isolatedHeadings.map(\.blockID) == ["h"])
        }

        @Test("A titled section whose first block is a full-page fixed page: heading on its own page, the page whole on the next")
        func titledFullPage() throws {
            let measuring = FixedPrintMeasuring(wholeSizes: ["f": PrintSize(width: 540, height: 720)])
            let document = PrintDocument(title: "T", sections: [
                PrintSection(id: "s", title: "Title", blocks: [.fixedPage(PrintFixedPage(id: "f", payload: 0))])])
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["s#title"], ["f"]])
            #expect(plan.pages[1].placements[0].scale == 1)
            #expect(plan.report.pageCount == 2)
            #expect(plan.report.isolatedHeadings.map(\.blockID) == ["s#title"])
            #expect(plan.report.blocks.first { $0.blockID == "f" }?.pages == [2])
        }

        @Test("A heading that can share a page with its block is not reported as isolated")
        func headingNotIsolated() throws {
            let plan = try Fixtures.paginator().paginate(
                PrintDocument(title: "T", sections: [PrintSection(id: "s", title: "Title", blocks: [Fixtures.table("t", rows: 3)])]),
                on: .usLetter)
            #expect(plan.report.isolatedHeadings.isEmpty)
            #expect(plan.pages.count == 1)
        }

        @Test("A table whose heading, header and first row cannot share a page puts the heading alone, then the table from its first row")
        func tableFirstRowTooTall() throws {
            // Header 20 + row 690 = 710 fits alone; with the heading 24 + 8 it is 742 > 720.
            // The second row (18) then no longer shares the page: 710 + 8 + 18 = 736 > 720.
            let measuring = FixedPrintMeasuring(elementHeights: ["t": [690, 18]])
            let document = PrintDocument(title: "T", sections: [
                PrintSection(id: "s", title: "Title", blocks: [Fixtures.table("t", rows: 2)])])
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.pages.map { $0.placements.map(\.blockID) } == [["s#title"], ["t"], ["t"]])
            #expect(plan.pages[1].placements[0].elements == 0..<1)
            #expect(plan.report.isolatedHeadings.map(\.blockID) == ["s#title"])
        }

        @Test("A heading alone is still refused when the block cannot fit even alone on a page")
        func headingAloneStillRefusesImpossible() {
            // A callout is never split (a paragraph now is, so it no longer stands for "cannot fit").
            let measuring = FixedPrintMeasuring(wholeSizes: ["p": PrintSize(width: 300, height: 2000)])
            let document = PrintDocument(title: "T", sections: [
                PrintSection(id: "s", title: "Title", blocks: [.callout(PrintCallout(id: "p", text: "x"))])])
            let error = Fixtures.failure { try Fixtures.paginator(measuring).paginate(document, on: .usLetter) }
            guard case .cannotFit(let block, let scale) = error else {
                Issue.record("expected cannotFit, got \(String(describing: error))")
                return
            }
            #expect(block.contains("p"))
            #expect(scale < 1)
        }

        @Test("A heading with nothing after it is placed (there is nothing to keep it with)")
        func trailingHeading() throws {
            let plan = try Fixtures.paginator().paginate(
                Fixtures.document(.heading(PrintHeading(id: "h", text: "End"))), on: .a4)
            #expect(plan.pages.count == 1)
        }

        // MARK: The page ceiling

        @Test("The ceiling is exact: 114 rows are 3 pages and pass a limit of 3; 115 rows are 4 and throw")
        func ceiling() throws {
            let options = PaginationOptions(pageLimit: 3)
            let paginator = Fixtures.paginator(options: options)
            let ok = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 114, columns: 1)), on: .usLetter)
            #expect(ok.pages.count == 3)
            let error = Fixtures.failure {
                try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 115, columns: 1)), on: .usLetter)
            }
            #expect(error == .tooManyPages(limit: 3))
        }

        @Test("The default ceiling is 60 pages")
        func defaultCeiling() throws {
            #expect(PaginationOptions().pageLimit == 60)
            let paginator = Fixtures.paginator()
            let ok = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 38 * 60, columns: 1)), on: .usLetter)
            #expect(ok.pages.count == 60)
            let error = Fixtures.failure {
                try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 38 * 60 + 1, columns: 1)), on: .usLetter)
            }
            #expect(error == .tooManyPages(limit: 60))
        }

        // MARK: Typed failures for bad input

        @Test("An unusable paper, bad options, a ragged row, an empty split and an empty document each throw their own error")
        func badInput() {
            let one = Fixtures.document(Fixtures.table("t", rows: 1))
            let tiny = PaperSize(width: 100, height: 100, margins: PageMargins(all: 60))
            if case .invalidPaper = Fixtures.failure({ try Fixtures.paginator().paginate(one, on: tiny) }) {} else {
                Issue.record("expected invalidPaper")
            }
            for options in [
                PaginationOptions(pageLimit: 0), PaginationOptions(nominalTypeSize: 0), PaginationOptions(minimumTypeSize: -1),
                PaginationOptions(blockSpacing: -1), PaginationOptions(blockSpacing: .nan),
            ] {
                if case .invalidOptions = Fixtures.failure({ try Fixtures.paginator(options: options).paginate(one, on: .a4) }) {} else {
                    Issue.record("expected invalidOptions for \(options)")
                }
            }
            let ragged = PrintTable(id: "r", columns: [PrintColumn(title: "A"), PrintColumn(title: "B")], rows: [["1", "2"], ["only"]])
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(.table(ragged)), on: .a4) }
                == .malformedTable(block: "r", row: 1))
            let split = PrintBlock.fixedPage(PrintFixedPage(id: "f", payload: 0, split: .segments(0)))
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(split), on: .a4) } == .invalidSplit(block: "f"))
            let empty = PrintDocument(title: "E", sections: [PrintSection(id: "s", title: "", blocks: [])])
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(empty, on: .a4) } == .emptyDocument)
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(PrintDocument(title: "E", sections: []), on: .a4) } == .emptyDocument)
        }

        @Test("A fixed page with a zero or non-finite nominal type size is refused, not divided by")
        func badNominal() {
            for size in [0.0, -3, .nan, .infinity] {
                let page = PrintBlock.fixedPage(PrintFixedPage(id: "f", payload: 0, nominalTypeSize: size))
                let error = Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(page), on: .a4) }
                guard case .invalidOptions = error else {
                    Issue.record("expected invalidOptions for nominal \(size), got \(String(describing: error))")
                    continue
                }
                #expect(error != .emptyDocument)
            }
        }

        @Test("A table with no columns is malformed, not an empty page")
        func noColumns() {
            let table = PrintTable(id: "t", columns: [], rows: [])
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: .a4) }
                == .malformedTable(block: "t", row: 0))
        }

        // MARK: Property: nothing is lost, nothing overflows, no heading is stranded

        @Test("Random documents on every paper: every element placed once in order, no overflow, scale within the floor, no stranded heading")
        func invariants() throws {
            var rng = SplitMix64(seed: 0x5EED_2026)
            var planned = 0
            for round in 0..<120 {
                let paper = Fixtures.papers[round % Fixtures.papers.count]
                let document = Self.randomDocument(&rng)
                let measuring = FixedPrintMeasuring(
                    rowHeight: Double.random(in: 10...40, using: &rng), pairHeight: Double.random(in: 10...30, using: &rng))
                let plan: PrintPlan
                do {
                    plan = try Fixtures.paginator(measuring).paginate(document, on: paper)
                } catch is PrintError {
                    continue  // a refusal is allowed; silent loss is not.
                }
                planned += 1
                Self.assertInvariants(plan, document: document, paper: paper, label: "round \(round) \(paper.name)")
            }
            #expect(planned > 60, "the generator should mostly produce plannable documents (planned \(planned))")
        }

        static func randomDocument(_ rng: inout SplitMix64) -> PrintDocument {
            var sections: [PrintSection] = []
            for s in 0..<Int.random(in: 1...4, using: &rng) {
                var blocks: [PrintBlock] = []
                for b in 0..<Int.random(in: 1...5, using: &rng) {
                    let id = "s\(s)b\(b)"
                    switch Int.random(in: 0..<5, using: &rng) {
                    case 0: blocks.append(.heading(PrintHeading(id: id, text: "H")))
                    case 1: blocks.append(Fixtures.table(id, rows: Int.random(in: 0...120, using: &rng), columns: Int.random(in: 1...7, using: &rng)))
                    case 2:
                        let count = Int.random(in: 0...30, using: &rng)
                        blocks.append(.paragraphs(PrintParagraphs(
                            id: id, paragraphs: (0..<count).map { _ in String(repeating: "w", count: Int.random(in: 1...400, using: &rng)) })))
                    case 3:
                        blocks.append(.keyValues(PrintKeyValues(
                            id: id, pairs: (0..<Int.random(in: 0...60, using: &rng)).map { PrintKeyValue(key: "k\($0)", value: "v") })))
                    default: blocks.append(.callout(PrintCallout(id: id, text: String(repeating: "c", count: Int.random(in: 1...300, using: &rng)))))
                    }
                }
                sections.append(PrintSection(id: "s\(s)", title: Bool.random(using: &rng) ? "Section \(s)" : "", blocks: blocks))
            }
            return PrintDocument(title: "random", sections: sections)
        }

        static func elementCount(_ block: PrintBlock) -> Int {
            switch block {
            case .heading, .callout, .fixedPage, .masthead, .group: 1
            case .cardGrid(let grid): grid.cards.count
            case .table(let table): table.rows.count
            case .paragraphs(let value): value.paragraphs.count
            case .keyValues(let value): value.pairs.count
            }
        }

        static func assertInvariants(_ plan: PrintPlan, document: PrintDocument, paper: PaperSize, label: String) {
            let all = plan.pages.flatMap(\.placements)
            // 1. Per block: elements placed are exactly 0..<count, once, in order.
            for (sectionIndex, section) in document.sections.enumerated() {
                for (blockIndex, block) in section.blocks.enumerated() {
                    let pieces = all.filter { $0.sectionIndex == sectionIndex && $0.blockIndex == blockIndex }
                    var next = 0
                    for piece in pieces {
                        #expect(piece.elements.lowerBound == next, "\(label) \(block.id)")
                        next = piece.elements.upperBound
                    }
                    let isEmptyTable: Bool = { if case .table(let table) = block { return table.rows.isEmpty }; return false }()
                    if isEmptyTable { #expect(pieces.count == 1, "\(label) \(block.id) empty table") }
                    #expect(next == elementCount(block), "\(label) \(block.id) lost or repeated content")
                    if case .table = block { #expect(pieces.allSatisfy { $0.includesHeader }, "\(label) \(block.id)") }
                }
            }
            // 2. No page overflows; placements are in order and do not overlap.
            for page in plan.pages {
                #expect(page.usedHeight <= paper.contentHeight + 1e-6, "\(label) page \(page.number) overflows")
                var edge = 0.0
                for placement in page.placements {
                    #expect(placement.y >= edge - 1e-9, "\(label) overlap")
                    edge = placement.y + placement.height
                }
            }
            // 3. Scale is in [floor, 1].
            for placement in all { #expect(placement.scale <= 1 && placement.scale >= Fixtures.floorScale - 1e-9, "\(label)") }
            // 4. A heading is never last on a page, unless it is the last thing in the document or the report says it had to
            // stand alone because the block after it needs a whole page.
            let isolated = Set(plan.report.isolatedHeadings.map(\.blockID))
            for (index, page) in plan.pages.enumerated() where index < plan.pages.count - 1 {
                guard let last = page.placements.last, last.kind == "heading" else { continue }
                #expect(isolated.contains(last.blockID), "\(label) page \(page.number) ends in a heading")
            }
            // 5. Page numbers are consecutive and the report agrees with the plan.
            #expect(plan.pages.map(\.number) == Array(1...plan.pages.count), "\(label)")
            #expect(plan.report.pageCount == plan.pages.count, "\(label)")
        }
    }
}
