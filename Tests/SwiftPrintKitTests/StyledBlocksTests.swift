import Foundation
import Testing
@testable import SwiftPrintKit

/// A paper with no margins, so the content area is the page and arithmetic is plain.
private func bare(_ base: PaperSize) -> PaperSize { base.with(margins: PageMargins(all: 0)) }

/// A square sheet 400 pt on a side with no margins: compact by class, 400 pt of content width and height.
private let square = PaperSize(name: "Square", width: 400, height: 400, margins: PageMargins(all: 0))

private func cards(_ count: Int, prefix: String = "Card") -> [PrintCard] {
    (0..<count).map { PrintCard(label: "#\($0)", title: "\(prefix) \($0)", chip: PrintChip("Open", tone: .emphasis), footer: "Builds on X") }
}

/// Records which cards a paginator asks about, and with how many columns pinned.
@MainActor
private final class CardRecorder: PrintMeasuring {
    var elements: [Int] = []
    var pinned: Set<Int> = []

    nonisolated func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        MainActor.assumeIsolated {
            if case .cardGrid(let grid) = block, case .element(let index) = part {
                elements.append(index)
                pinned.insert(grid.pinnedColumns ?? -1)
            }
            return PrintSize(width: width, height: 40)
        }
    }
}

extension AllTests {
    @Suite("Paper classes")
    struct PaperClassTests {
        @Test("A paper's class follows its short edge, not its orientation",
              arguments: [
                  (PaperSize.a5, PaperClass.compact), (.usLetter, .standard), (.a4, .standard), (.legal, .standard),
                  (.a3, .large), (.tabloid, .large),
              ])
        func classes(paper: PaperSize, expected: PaperClass) {
            #expect(paper.paperClass == expected)
            #expect(paper.landscape().paperClass == expected)
        }
    }

    @Suite("Card grid: how many columns")
    struct CardColumnTests {
        /// Content width, paper class and the columns that must come out, for a grid asking 2/3/4 with 150 pt cards and a 16 pt gutter.
        @Test("The count is the class's request limited by what the width holds, never below one",
              arguments: [
                  (300.0, PaperClass.standard, 1), (315.0, .standard, 1), (316.0, .standard, 2), (400.0, .standard, 2), (500.0, .standard, 3), (700.0, .standard, 3),
                  (700.0, .large, 4), (1100.0, .large, 4), (340.0, .large, 2), (400.0, .compact, 2),
                  (900.0, .compact, 2), (0.0, .standard, 1), (-50.0, .standard, 1), (Double.nan, .standard, 1),
              ])
        func count(width: Double, paperClass: PaperClass, expected: Int) {
            let grid = PrintCardGrid(id: "g", cards: cards(6))
            #expect(grid.columnCount(contentWidth: width, paperClass: paperClass) == expected)
        }

        @Test("A grid can ask for its own columns, minimum width and gutter")
        func custom() {
            let grid = PrintCardGrid(id: "g", cards: cards(6), columns: PrintCardColumns(all: 6), minimumCardWidth: 100, gutter: 10)
            #expect(grid.columnCount(contentWidth: 640, paperClass: .standard) == 5)   // floor(650 / 110)
            #expect(grid.columnCount(contentWidth: 660, paperClass: .compact) == 6)    // floor(670 / 110) = 6
        }

        @Test("A pinned grid keeps the count it was given")
        func pinned() {
            let grid = PrintCardGrid(id: "g", cards: cards(3)).pinned(columns: 2)
            #expect(grid.pinnedColumns == 2)
            #expect(grid.columnCount(contentWidth: 1000, paperClass: .large) == 2)
            #expect(PrintCardGrid(id: "g", cards: cards(3)).pinnedColumns == nil)
        }
    }

    @Suite("Card grid: pagination")
    struct CardGridPaginationTests {
        private func plan(
            _ grid: PrintCardGrid, paper: PaperSize, heights: [Double]? = nil, extra: [PrintBlock] = []
        ) throws -> PrintPlan {
            var measuring = FixedPrintMeasuring()
            if let heights { measuring.elementHeights[grid.id] = heights }
            return try Fixtures.paginator(measuring).paginate(Fixtures.document(.cardGrid(grid)), on: paper)
        }

        @Test("Twelve cards on Letter flow in three columns; whole rows are placed, in reading order, none split",
              arguments: [PaperSize.usLetter.portrait(), PaperSize.usLetter.landscape()])
        func rowsInOrder(paper: PaperSize) throws {
            let paper = bare(paper)
            let grid = PrintCardGrid(id: "g", cards: cards(12))
            // 160-point cards, three to a row, four rows: 640 pt. Portrait is 792 tall and holds them all; landscape is 612 tall and
            // holds three rows, then one on the next page.
            let result = try plan(grid, paper: paper, heights: Array(repeating: 160, count: 12))
            let placements = Fixtures.placements(result, block: "g")
            #expect(placements.allSatisfy { $0.cardColumns == 3 })
            #expect(placements.allSatisfy { $0.elements.lowerBound % 3 == 0 }, "a slice starts at the first card of a row")
            let covered = placements.flatMap { Array($0.elements) }
            #expect(covered == Array(0..<12), "every card exactly once, in reading order")
            #expect(result.report.blocks.first { $0.blockID == "g" }?.cardColumns == 3)
            if paper.orientation == .landscape { #expect(result.pages.count == 2) } else { #expect(result.pages.count == 1) }
        }

        @Test("The columns follow the paper class: A5 two, Letter three, Tabloid four")
        func columnsByClass() throws {
            let grid = PrintCardGrid(id: "g", cards: cards(12))
            let a5 = try plan(grid, paper: bare(PaperSize.a5.portrait()))
            let letter = try plan(grid, paper: bare(PaperSize.usLetter.portrait()))
            let tabloid = try plan(grid, paper: bare(PaperSize.tabloid.landscape()))
            #expect(Fixtures.placements(a5, block: "g").first?.cardColumns == 2)
            #expect(Fixtures.placements(letter, block: "g").first?.cardColumns == 3)
            #expect(Fixtures.placements(tabloid, block: "g").first?.cardColumns == 4)
        }

        @Test("A row is as tall as its tallest card")
        func rowHeightIsTheMaximum() throws {
            let grid = PrintCardGrid(id: "g", cards: cards(6), columns: PrintCardColumns(all: 3))
            let result = try plan(grid, paper: bare(.usLetter), heights: [50, 90, 60, 40, 30, 20])
            let placement = try #require(Fixtures.placements(result, block: "g").first)
            #expect(placement.elements == 0..<6)
            #expect(placement.height == 90 + 8 * 0 + 40, "rows are 90 and 40 tall; the plan adds no spacing inside a block")
        }

        @Test("A card is never split: a row that does not fit the page moves whole to the next")
        func noSplitCard() throws {
            let grid = PrintCardGrid(id: "g", cards: cards(4), columns: PrintCardColumns(all: 2))
            // Content is 400 pt wide and tall: two columns fit, and rows of 250 pt take one page each.
            let result = try plan(grid, paper: square, heights: Array(repeating: 250, count: 4))
            let placements = Fixtures.placements(result, block: "g")
            #expect(result.pages.count == 2)
            #expect(placements.map(\.elements) == [0..<2, 2..<4])
            #expect(placements.allSatisfy { $0.height == 250 })
        }

        @Test("A card taller than a page throws cannotFit rather than split or shrink below the floor")
        func tooTall() {
            let grid = PrintCardGrid(id: "g", cards: cards(3))
            let failure = Fixtures.failure { try plan(grid, paper: square, heights: [900, 10, 10]) }
            var named = ""
            if case .cannotFit(let block, _) = failure { named = block }
            #expect(named.contains("g"), "expected cannotFit naming the grid, got \(String(describing: failure))")
        }

        @Test("Narrow paper with a single-column fallback gives one card per row")
        func singleColumnFallback() throws {
            let grid = PrintCardGrid(id: "g", cards: cards(4), narrowFallback: .singleColumn)
            let narrow = PaperSize(name: "Narrow", width: 220, height: 800, margins: PageMargins(all: 0))
            let result = try plan(grid, paper: narrow, heights: [60, 60, 60, 60])
            let placements = Fixtures.placements(result, block: "g")
            #expect(placements.first?.cardColumns == 1)
            #expect(placements.first?.isTableFallback == false)
            #expect(placements.flatMap { Array($0.elements) } == [0, 1, 2, 3])
        }

        @Test("Narrow paper with a table fallback plans the cards as a table and says so")
        func tableFallback() throws {
            let grid = PrintCardGrid(id: "g", cards: cards(30), narrowFallback: .table)
            let narrow = PaperSize(name: "Narrow", width: 220, height: 300, margins: PageMargins(all: 0))
            let result = try plan(grid, paper: narrow)
            let placements = Fixtures.placements(result, block: "g")
            #expect(placements.allSatisfy { $0.isTableFallback })
            #expect(placements.allSatisfy { $0.includesHeader }, "a table slice repeats its header")
            #expect(placements.flatMap { Array($0.elements) } == Array(0..<30), "every card is a row, in order")
            let report = try #require(result.report.blocks.first { $0.blockID == "g" })
            #expect(report.usedTableFallback)
            #expect(!report.droppedColumns.isEmpty, "the table could not hold every column at 220 pt, and says which it dropped")
        }

        @Test("As a table the cards keep their order and their chips")
        func asTable() {
            let grid = PrintCardGrid(id: "g", cards: [
                PrintCard(label: "#1", title: "Alpha", description: "Words", chip: PrintChip("Open", tone: .emphasis), footer: "Foot"),
                PrintCard(label: "#2", title: "Beta", chip: PrintChip("Closed", tone: .positive)),
            ])
            let table = grid.asTable()
            #expect(table.id == "g")
            #expect(table.columns.map(\.title) == ["Label", "Title", "Status", "Description", "Footer"])
            #expect(table.rows == [["#1", "Alpha", "Open", "Words", "Foot"], ["#2", "Beta", "Closed", "", ""]])
            #expect(table.cellStyles[PrintCellAddress(row: 0, column: 2)]?.chip == true)
            #expect(table.cellStyles[PrintCellAddress(row: 1, column: 2)]?.tone == .positive)
            #expect(Fixtures.failure { try Fixtures.paginator().paginate(Fixtures.document(.table(table)), on: .usLetter) } == nil)
        }

        @Test("A grid with no cards places nothing and does not throw")
        func empty() throws {
            let result = try Fixtures.paginator().paginate(
                Fixtures.document(.cardGrid(PrintCardGrid(id: "g", cards: [])), .callout(PrintCallout(id: "c", text: "x"))),
                on: .usLetter)
            #expect(Fixtures.placements(result, block: "g").isEmpty)
        }

        @MainActor
        @Test("The measurer is asked for each card, once, at the width of the page and with the columns pinned")
        func measuredPerCard() throws {
            let recorder = CardRecorder()
            let grid = PrintCardGrid(id: "g", cards: cards(7))
            _ = try Paginator(measuring: recorder).paginate(Fixtures.document(.cardGrid(grid)), on: bare(.usLetter))
            #expect(recorder.elements.sorted() == Array(0..<7))
            #expect(recorder.pinned == [3])
        }

        @Test("Cards, chips and tones add nothing to pagination beyond what the measurer reports")
        func stylesDoNotPaginate() throws {
            var plain = PrintTable(id: "t", columns: [PrintColumn(title: "A", priority: .required), PrintColumn(title: "B")],
                                   rows: Fixtures.rows(60, columns: 2))
            var styled = plain
            for row in 0..<60 { styled.cellStyles[PrintCellAddress(row: row, column: 1)] = .chip(.positive, marker: .tone) }
            plain.cellStyles = [:]
            let paginator = Fixtures.paginator()
            let first = try paginator.paginate(Fixtures.document(.table(plain)), on: .usLetter)
            let second = try paginator.paginate(Fixtures.document(.table(styled)), on: .usLetter)
            #expect(first == second)
        }
    }

    @Suite("Table cell styles")
    struct CellStyleTests {
        @Test("Dropping a column moves the styles of the columns that remain onto their new positions")
        func remap() {
            let columns = (0..<4).map { PrintColumn(title: "C\($0)") }
            var table = PrintTable(id: "t", columns: columns, rows: [["a", "b", "c", "d"], ["e", "f", "g", "h"]])
            table.cellStyles[PrintCellAddress(row: 1, column: 3)] = .chip(.negative)
            table.cellStyles[PrintCellAddress(row: 0, column: 1)] = .tinted(.positive)
            let reduced = Paginator.reduce(table, to: [0, 1, 3])
            #expect(reduced.cellStyles[PrintCellAddress(row: 1, column: 2)] == .chip(.negative))
            #expect(reduced.cellStyles[PrintCellAddress(row: 0, column: 1)] == .tinted(.positive))
            let dropped = Paginator.reduce(table, to: [0, 2])
            #expect(dropped.cellStyles.isEmpty, "a style on a dropped column goes with it")
        }

        @Test("Every tone owns a marker shape of its own, so status survives a grayscale printer")
        func markersDiffer() {
            let shapes = PrintTone.allCases.map(\.markerShape)
            #expect(Set(shapes).count == PrintTone.allCases.count)
        }
    }

    @Suite("Masthead")
    struct MastheadTests {
        @Test("Its height is accounted: the next block starts below it")
        func heightAccounted() throws {
            var measuring = FixedPrintMeasuring()
            measuring.mastheadHeight = 120
            let masthead = PrintMasthead(id: "m", title: "Stack Map", subtitle: "Scanned today",
                                         facts: [PrintMastheadFact(label: "Packages", value: "105")])
            let document = Fixtures.document(.masthead(masthead), .callout(PrintCallout(id: "c", text: "Hello")))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            let first = try #require(plan.pages.first?.placements.first)
            #expect(first.blockID == "m")
            #expect(first.kind == "masthead")
            #expect(first.y == 0 && first.height == 120)
            #expect(plan.pages.first?.placements.dropFirst().first?.y == 128)
        }

        @Test("A masthead is never split and one taller than a page throws")
        func unsplittable() {
            var measuring = FixedPrintMeasuring()
            measuring.mastheadHeight = 5_000
            let document = Fixtures.document(.masthead(PrintMasthead(id: "m", title: "T")))
            let failure = Fixtures.failure { try Fixtures.paginator(measuring).paginate(document, on: .usLetter) }
            var refused = false
            if case .cannotFit = failure { refused = true }
            #expect(refused, "expected cannotFit, got \(String(describing: failure))")
        }
    }

    @Suite("Keeping blocks together")
    struct KeepTests {
        /// A page 200 pt tall with no margins. Fixed rules: heading 24, pair 16, 14 per line of prose at 6 pt per character.
        private let page = PaperSize(name: "Short", width: 600, height: 200, margins: PageMargins(all: 0))

        private func filler(_ height: Double) -> PrintBlock { .callout(PrintCallout(id: "filler", text: "x")) }

        private func measuring(fill height: Double) -> FixedPrintMeasuring {
            var measuring = FixedPrintMeasuring()
            measuring.wholeSizes["filler"] = PrintSize(width: 600, height: height)
            return measuring
        }

        private func detail(_ id: String) -> [PrintBlock] {
            [
                .heading(PrintHeading(id: "\(id).h", text: "Gap", level: 3)),
                .paragraphs(PrintParagraphs(id: "\(id).p", paragraphs: ["One", "Two"])),
                .keyValues(PrintKeyValues(id: "\(id).kv", pairs: [PrintKeyValue(key: "State", value: "Open"), PrintKeyValue(key: "By", value: "X")])),
            ]
        }

        @Test("Without a group, the blocks split across the page; with one, they move together and stay whole")
        func groupMoves() throws {
            // Filler 90, then 8 gap, then a detail of heading 24 + 8 + paragraphs (2 x 14) + 8 + pairs (2 x 16) = 24+8+28+8+32 = 100.
            // Room left after the filler is 200 - 90 - 8 = 102 if the detail were 100 it would just fit, so make it not fit: 3 pairs.
            var blocks = detail("a")
            blocks[2] = .keyValues(PrintKeyValues(id: "a.kv", pairs: (0..<4).map { PrintKeyValue(key: "k\($0)", value: "v") }))
            let measuring = measuring(fill: 100)
            let loose = Fixtures.document(filler(100), blocks[0], blocks[1], blocks[2])
            let loosePlan = try Fixtures.paginator(measuring).paginate(loose, on: page)
            let pagesOfLoose = Set(loosePlan.pages.filter { $0.placements.contains { $0.blockID.hasPrefix("a.") } }.map(\.number))
            #expect(pagesOfLoose.count == 2, "without a group the detail straddles the page break")

            let grouped = Fixtures.document(filler(100), .group(PrintGroup(id: "grp", blocks: blocks)))
            let plan = try Fixtures.paginator(measuring).paginate(grouped, on: page)
            let pages = Set(plan.pages.filter { $0.placements.contains { $0.blockID.hasPrefix("a.") } }.map(\.number))
            #expect(pages == [2], "the group starts a fresh page and is whole on it")
            let members = plan.pages[1].placements.filter { $0.blockID.hasPrefix("a.") }
            #expect(members.map(\.blockID) == ["a.h", "a.p", "a.kv"])
            #expect(members.map(\.memberIndex) == [0, 1, 2])
            #expect(members.allSatisfy { $0.blockIndex == 1 })
            #expect(plan.report.blocks.filter { $0.groupID == "grp" }.map(\.blockID) == ["a.h", "a.p", "a.kv"])
            #expect(plan.report.splitGroups.isEmpty)
        }

        @Test("A group that fits the room left stays where it is")
        func groupStays() throws {
            let measuring = measuring(fill: 20)
            let grouped = Fixtures.document(filler(20), .group(PrintGroup(id: "grp", blocks: detail("a"))))
            let plan = try Fixtures.paginator(measuring).paginate(grouped, on: page)
            #expect(plan.pages.count == 1)
        }

        @Test("A group too big for any page splits under the usual rules and is reported")
        func groupTooBig() throws {
            let rows = (0..<40).map { PrintKeyValue(key: "k\($0)", value: "v") }
            let blocks: [PrintBlock] = [.heading(PrintHeading(id: "big.h", text: "Big", level: 3)),
                                        .keyValues(PrintKeyValues(id: "big.kv", pairs: rows))]
            let plan = try Fixtures.paginator().paginate(Fixtures.document(.group(PrintGroup(id: "big", blocks: blocks))), on: page)
            #expect(plan.pages.count > 1)
            #expect(plan.report.splitGroups == ["big"])
            #expect(Fixtures.placements(plan, block: "big.kv").flatMap { Array($0.elements) } == Array(0..<40))
        }

        @Test("A heading before a group does not end a page alone when the group moves on")
        func headingFollowsGroup() throws {
            let measuring = measuring(fill: 100)
            var blocks = detail("a")
            blocks[2] = .keyValues(PrintKeyValues(id: "a.kv", pairs: (0..<4).map { PrintKeyValue(key: "k\($0)", value: "v") }))
            let document = PrintDocument(title: "T", sections: [
                PrintSection(id: "f", title: "", blocks: [filler(100)]),
                PrintSection(id: "s", title: "Section", blocks: [.group(PrintGroup(id: "grp", blocks: blocks))]),
            ])
            let plan = try Fixtures.paginator(measuring).paginate(document, on: page)
            let section = try #require(plan.pages.first { $0.placements.contains { $0.blockID == "s#title" } })
            #expect(section.placements.contains { $0.blockID == "a.h" }, "the section heading sits with the group, not alone on page 1")
        }

        @Test("Keep with next changes nothing when everything fits one page")
        func keepWithNextWhenItFits() throws {
            let measuring = measuring(fill: 70)
            func make(keep: Bool) -> PrintDocument {
                Fixtures.document(
                    filler(70),
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: ["One", "Two", "Three", "Four"], keepWithNext: keep)),
                    .keyValues(PrintKeyValues(id: "kv", pairs: (0..<3).map { PrintKeyValue(key: "k\($0)", value: "v") })))
            }
            let plain = try Fixtures.paginator(measuring).paginate(make(keep: false), on: page)
            let kept = try Fixtures.paginator(measuring).paginate(make(keep: true), on: page)
            #expect(plain.pages.count == 1)
            #expect(kept.pages == plain.pages)
        }

        @Test("Keep with next moves the last element when the pair does not fit, and degrades when the pair fits no page")
        func keepWithNextMoves() throws {
            let measuring = measuring(fill: 100)
            func make(keep: Bool, pairs: Int) -> PrintDocument {
                Fixtures.document(
                    filler(100),
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: ["One", "Two", "Three"], keepWithNext: keep)),
                    .keyValues(PrintKeyValues(id: "kv", pairs: (0..<pairs).map { PrintKeyValue(key: "k\($0)", value: "v") })))
            }
            // After the filler there are 92 pt. Three paragraphs (42) fit, ending at 142, with 58 left: the first pair (8 + 16) fits too. Make
            // the paragraphs four lines tall each so the pair does not fit beside the last one.
            var tall = measuring
            tall.elementHeights["p"] = [20, 20, 40]
            let plain = try Fixtures.paginator(tall).paginate(make(keep: false, pairs: 3), on: page)
            let kept = try Fixtures.paginator(tall).paginate(make(keep: true, pairs: 3), on: page)
            // 100 + 8 + 20 + 20 + 40 = 188 on page 1; the first pair needs 24 more = 212 > 200.
            #expect(Fixtures.placements(plain, block: "p").map(\.elements) == [0..<3], "plain: all paragraphs stay, pairs go to page 2")
            #expect(Fixtures.placements(plain, block: "kv").first?.y == 0)
            #expect(Fixtures.placements(kept, block: "p").map(\.elements) == [0..<2, 2..<3], "kept: the last paragraph moves with the pairs")
            let movedPage = kept.pages.first { $0.placements.contains { $0.blockID == "kv" } }
            #expect(movedPage?.placements.first?.blockID == "p", "the page that holds the pairs opens with the paragraph")

            // The pair cannot fit any page: nothing throws and the blocks flow as before.
            var huge = measuring
            huge.elementHeights["p"] = [20, 20, 190]
            huge.elementHeights["kv"] = [190, 190, 190]
            let degraded = try Fixtures.paginator(huge).paginate(make(keep: true, pairs: 3), on: page)
            #expect(Fixtures.placements(degraded, block: "p").flatMap { Array($0.elements) } == [0, 1, 2])
            #expect(Fixtures.placements(degraded, block: "kv").flatMap { Array($0.elements) } == [0, 1, 2])
        }

        @Test("A heading is not stranded above a kept paragraph that moves on with the block it introduces")
        func headingFollowsKeptParagraph() throws {
            let measuring = measuring(fill: 100)
            let document = PrintDocument(title: "T", sections: [
                PrintSection(id: "f", title: "", blocks: [filler(100)]),
                PrintSection(id: "s", title: "Section", blocks: [
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: ["Intro"], keepWithNext: true)),
                    .keyValues(PrintKeyValues(id: "kv", pairs: [PrintKeyValue(key: "k", value: "v")])),
                ]),
            ])
            var tight = measuring
            tight.elementHeights["kv"] = [60]
            tight.elementHeights["p"] = [30]
            // 100 + 8 + heading 24 + 8 + 30 = 170; the pair (8 + 60) would end at 238: the paragraph moves, so the heading must too.
            let plan = try Fixtures.paginator(tight).paginate(document, on: page)
            let headingPage = try #require(plan.pages.first { $0.placements.contains { $0.blockID == "s#title" } })
            #expect(headingPage.placements.contains { $0.blockID == "p" })
        }

        @Test("Key-values keep with the next block too")
        func keyValuesKeep() throws {
            var measuring = measuring(fill: 130)
            measuring.elementHeights["kv"] = [16, 16]
            let kvBlock = PrintBlock.keyValues(PrintKeyValues(
                id: "kv", pairs: [PrintKeyValue(key: "a", value: "1"), PrintKeyValue(key: "b", value: "2")], keepWithNext: true))
            let document = Fixtures.document(filler(130), kvBlock, .callout(PrintCallout(id: "after", text: "after")))
            let plan = try Fixtures.paginator(measuring).paginate(document, on: page)
            // 130 + 8 + 32 = 170, the callout (14) needs 8 + 14 = 22 more = 192 <= 200: all together on page 1.
            #expect(plan.pages.count == 1)
            var tight = measuring
            tight.elementHeights["kv"] = [16, 30]
            let moved = try Fixtures.paginator(tight).paginate(document, on: page)
            // 130 + 8 + 46 = 184; the callout needs 22 more: no. The second pair moves to page 2 with the callout.
            #expect(Fixtures.placements(moved, block: "kv").map(\.elements) == [0..<1, 1..<2])
        }
    }

    @Suite("Styled blocks and the async plan")
    struct StyledAsyncTests {
        private func document() -> PrintDocument {
            let grid = PrintCardGrid(id: "g", cards: cards(24))
            return PrintDocument(title: "Styled", sections: [
                PrintSection(id: "a", title: "Cards", blocks: [
                    .masthead(PrintMasthead(id: "m", title: "Title")), .cardGrid(grid),
                    .group(PrintGroup(id: "grp", blocks: [.heading(PrintHeading(id: "h", text: "H", level: 3)),
                                                          .paragraphs(PrintParagraphs(id: "p", paragraphs: ["x"]))])),
                ]),
            ])
        }

        @MainActor
        @Test("The async plan equals the synchronous one for the new blocks", arguments: [PaperSize.a5.portrait(), .usLetter, .a3.portrait()])
        func equalsSync(paper: PaperSize) async throws {
            let paginator = Fixtures.paginator()
            let expected = try paginator.paginate(document(), on: paper)
            let actual = try await paginator.paginate(document(), on: paper, progress: nil)
            #expect(actual == expected)
        }

        @MainActor
        @Test("It suspends between cards, and a cancel during the grid stops it")
        func suspendsPerCard() async throws {
            let measuring = TickingMeasuring()
            let ticker = measuring.startTicker()
            defer { ticker.cancel() }
            let plan = try await Fixtures.paginator(measuring).paginate(document(), on: .usLetter, progress: nil)
            #expect(plan.pages.count >= 1)
            #expect(measuring.suspensionPoints >= 24, "one turn for others per card: \(measuring.suspensionPoints)")

            let cancelling = TickingMeasuring()
            let task = Task { @MainActor in
                try await Fixtures.paginator(cancelling).paginate(self.document(), on: .usLetter, progress: nil)
            }
            cancelling.onCall = { count in if count == 10 { task.cancel() } }
            let result = await task.result
            #expect(AsyncFixtures.wasCancelled(result))
        }

        @MainActor
        @Test("Progress counts a group's members and every block")
        func progressCounts() async throws {
            let (stream, continuation) = AsyncStream.makeStream(of: PrintProgress.self)
            _ = try await Fixtures.paginator().paginate(document(), on: .usLetter) { continuation.yield($0) }
            continuation.finish()
            let reports = await AsyncFixtures.collect(stream)
            let last = try #require(reports.last)
            #expect(last.blockCount == 1 + 1 + 1 + 2, "a section title, a masthead, a grid, and the group's two members")
            #expect(last.blocksPlanned == last.blockCount)
            for (earlier, later) in zip(reports, reports.dropFirst()) { #expect(later.fraction >= earlier.fraction) }
        }
    }
}
