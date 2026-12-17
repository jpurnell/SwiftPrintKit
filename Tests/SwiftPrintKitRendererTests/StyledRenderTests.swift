#if canImport(SwiftUI) && canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftUI
import Testing

/// The styled blocks, drawn: a real PDF, read back.
enum StyledSamples {
    /// The Swiss-like look, from plain metrics and the standard palette: no design-token package is involved at this layer.
    static func style(grayscale: Bool = false) -> PrintStyle {
        PrintStyle(metrics: PrintMetrics(), palette: grayscale ? PrintPalette.standard.grayscale() : .standard)
    }

    static let papers: [PaperSize] = [
        PaperSize.usLetter.portrait(), PaperSize.usLetter.landscape(), PaperSize.a4.portrait(), PaperSize.a3.landscape(),
        PaperSize.a5.portrait(),
    ]

    /// The paper with the metrics' margins, as an adopter would use it.
    static func paper(_ base: PaperSize) -> PaperSize {
        let margin: Double
        switch base.paperClass {
        case .compact: margin = 36
        case .standard: margin = 54
        case .large: margin = 72
        }
        return base.with(margins: PageMargins(all: margin))
    }

    static func cards(_ count: Int, first: Int = 0) -> [PrintCard] {
        let tones: [PrintTone] = [.emphasis, .positive, .caution, .negative, .neutral]
        let words = ["Open", "Closed", "In progress", "Blocked", "Planned"]
        return (0..<count).map { index in
            let number = first + index
            return PrintCard(
                label: "#\(number + 1)", title: Samples.token(number),
                description: "Shared colour, type and spacing for every surface the portfolio prints on, described at some length.",
                chip: PrintChip(words[index % words.count], tone: tones[index % tones.count]),
                footer: "Builds on SwiftCLIKit and SwiftGUIKit")
        }
    }

    static func cardDocument(count: Int = 12) -> PrintDocument {
        PrintDocument(title: "Stack Map", subtitle: "Scanned today", sections: [
            PrintSection(id: "gaps", title: "Gaps", blocks: [.cardGrid(PrintCardGrid(id: "grid", cards: cards(count)))]),
        ])
    }

    /// The darkest-pixel count in a band of a page, to see that something was drawn there.
    static func dark(_ bitmap: Bitmap, x: ClosedRange<Int>, y: ClosedRange<Int>) -> Int {
        var count = 0
        for row in y { for column in x where bitmap.pixel(x: column, y: row) < 100 { count += 1 } }
        return count
    }
}

extension RendererTests {
    @MainActor @Suite("Styled blocks drawn to a real PDF")
    struct StyledRenderTests {
        @Test("A card grid prints every card's words, once, in reading order, with no image content, on five papers",
              arguments: StyledSamples.papers)
        func cardGridText(base: PaperSize) throws {
            let paper = StyledSamples.paper(base)
            let printed = try PDFExporter(style: StyledSamples.style()).export(StyledSamples.cardDocument(), paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount == printed.report.pageCount)
            #expect(imageCount(in: printed.data) == 0, "cards are vector")
            let text = read.allText
            var last = text.startIndex
            for number in 0..<12 {
                let token = Samples.token(number)
                #expect(read.occurrences(of: token) == 1, "\(token) on \(Samples.label(base))")
                guard let range = text.range(of: token) else { continue }
                #expect(range.lowerBound >= last, "card \(number) is out of reading order on \(Samples.label(base))")
                last = range.lowerBound
            }
            for word in ["Open", "Closed", "In progress", "Blocked", "Planned"] {
                #expect(read.occurrences(of: word) >= 2, "the chip's words: \(word)")
            }
            #expect(read.occurrences(of: "Builds on SwiftCLIKit") == 12)
            let grid = try #require(report(printed, block: "grid"))
            #expect(grid.cardColumns >= 1)
        }

        @Test("A card is whole on one page: its title, label, chip and footer are on the same page")
        func cardsNotSplit() throws {
            let paper = StyledSamples.paper(PaperSize.a5.portrait())
            let printed = try PDFExporter(style: StyledSamples.style()).export(StyledSamples.cardDocument(count: 30), paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount >= 2)
            var footersSeen = 0
            for index in 0..<read.pageCount {
                let text = try read.text(of: index)
                let titles = (0..<30).filter { text.contains(Samples.token($0)) }.count
                let footers = text.components(separatedBy: "Builds on SwiftCLIKit").count - 1
                #expect(titles == footers, "page \(index): \(titles) titles but \(footers) footers: a card was split")
                footersSeen += footers
            }
            #expect(footersSeen == 30)
        }

        @Test("The card grid reflows with the paper: more columns on a wide sheet than a narrow one")
        func columnsByPaper() throws {
            let narrow = try PDFExporter(style: StyledSamples.style())
                .export(StyledSamples.cardDocument(), paper: StyledSamples.paper(PaperSize.a5.portrait()))
            let wide = try PDFExporter(style: StyledSamples.style())
                .export(StyledSamples.cardDocument(), paper: StyledSamples.paper(PaperSize.a3.landscape()))
            let narrowGrid = try #require(report(narrow, block: "grid"))
            let wideGrid = try #require(report(wide, block: "grid"))
            #expect(narrowGrid.cardColumns == 2)
            #expect(wideGrid.cardColumns == 4)
            #expect(wide.pageCount < narrow.pageCount)
        }

        @Test("A narrow sheet with a table fallback prints the cards as table rows, words and all")
        func tableFallbackDrawn() throws {
            let sheet = PaperSize(name: "Narrow", width: 260, height: 700, margins: PageMargins(all: 24))
            let grid = PrintCardGrid(id: "grid", cards: StyledSamples.cards(8), narrowFallback: .table)
            let document = Samples.bare(.cardGrid(grid))
            let printed = try PDFExporter(style: StyledSamples.style()).export(document, paper: sheet)
            let read = try ReadBack(printed.data)
            #expect(report(printed, block: "grid")?.usedTableFallback == true)
            for number in 0..<8 { #expect(read.occurrences(of: Samples.token(number)) == 1) }
            #expect(read.allText.contains("Open"))
        }

        @Test("A chip is drawn: the same cell with a chip has more ink than without, and the words are the same")
        func chipsDrawn() throws {
            let columns = [PrintColumn(title: "Package", priority: .required), PrintColumn(title: "Status", priority: .required)]
            var table = PrintTable(id: "t", columns: columns, rows: [["Alpha", "Shipped"], ["Beta", "Planned"]])
            let plain = try PDFExporter(style: StyledSamples.style()).export(Samples.bare(.table(table)), paper: .usLetter)
            table.cellStyles[PrintCellAddress(row: 0, column: 1)] = .chip(.positive, marker: .tone)
            table.cellStyles[PrintCellAddress(row: 1, column: 1)] = .chip(.caution, marker: .tone)
            let chipped = try PDFExporter(style: StyledSamples.style()).export(Samples.bare(.table(table)), paper: .usLetter)
            let words = try ReadBack(chipped.data).allText
            #expect(words.contains("Shipped") && words.contains("Planned"), "a chip carries its word")
            #expect(imageCount(in: chipped.data) == 0)
            let before = try #require(Bitmap(pdf: plain.data, page: 1))
            let after = try #require(Bitmap(pdf: chipped.data, page: 1))
            let inkBefore = StyledSamples.dark(before, x: 0...611, y: 0...791)
            let inkAfter = StyledSamples.dark(after, x: 0...611, y: 0...791)
            #expect(inkAfter > inkBefore, "the outline and marker add ink: \(inkBefore) -> \(inkAfter)")
        }

        @Test("Each tone's marker is drawn in a shape of its own, so the ink differs shape to shape")
        func markersDiffer() throws {
            var inks: [Int] = []
            for tone in PrintTone.allCases {
                var table = PrintTable(id: "t", columns: [PrintColumn(title: "S", priority: .required)], rows: [["Word"]])
                table.cellStyles[PrintCellAddress(row: 0, column: 0)] = .tinted(tone, marker: .tone)
                let printed = try PDFExporter(style: StyledSamples.style(grayscale: true)).export(Samples.bare(.table(table)), paper: .usLetter)
                let bitmap = try #require(Bitmap(pdf: printed.data, page: 1))
                inks.append(StyledSamples.dark(bitmap, x: 0...611, y: 0...400))
            }
            #expect(Set(inks).count >= 3, "five tones drew at least three different amounts of ink: \(inks)")
        }

        @Test("A key's value can be a chip, and the label role sets keys in capitals")
        func labelsAndKeyChips() throws {
            let pairs = [PrintKeyValue(key: "Scanned", value: "Today"), PrintKeyValue(key: "State", value: "Open", chipTone: .emphasis)]
            let printed = try PDFExporter(style: StyledSamples.style()).export(
                Samples.bare(.keyValues(PrintKeyValues(id: "kv", pairs: pairs))), paper: .usLetter)
            let text = try ReadBack(printed.data).allText
            #expect(text.contains("SCANNED") && text.contains("STATE"), "labels are capitals: \(text)")
            #expect(text.contains("Today") && text.contains("Open"))
            let legacy = try PDFExporter().export(Samples.bare(.keyValues(PrintKeyValues(id: "kv", pairs: pairs))), paper: .usLetter)
            #expect(try ReadBack(legacy.data).allText.contains("Scanned"), "the standard style keeps the 0.9 look")
        }

        @Test("A heading's rule weight follows its level: a heavy ink rule above a section heading, hairlines for lower levels")
        func headingRules() throws {
            let heading = PrintBlock.heading(PrintHeading(id: "h", text: "Gaps", level: 1))
            let low = PrintBlock.heading(PrintHeading(id: "h3", text: "Gap", level: 3))
            let legacy = SwiftUIPrintMeasuring(style: .standard)
            let styled = SwiftUIPrintMeasuring(style: StyledSamples.style())
            let legacyHeight = legacy.measure(heading, part: .whole, width: 400).height
            let styledHeight = styled.measure(heading, part: .whole, width: 400).height
            #expect(styledHeight >= 3, "a 3 pt rule is part of what the heading measures")
            #expect(styledHeight != legacyHeight)
            #expect(styled.measure(low, part: .whole, width: 400).height < styledHeight)
            // The rule is drawn: a band of dark pixels across the content width at the top of the first heading.
            let printed = try PDFExporter(style: StyledSamples.style()).export(
                PrintDocument(title: "T", subtitle: "", sections: [PrintSection(id: "s", title: "Heavy", blocks: [
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: ["Body"]))])]),
                paper: StyledSamples.paper(.usLetter))
            let bitmap = try #require(Bitmap(pdf: printed.data, page: 1))
            let top = Int(StyledSamples.paper(.usLetter).margins.top)
            var rows = 0
            for y in top...(top + 40) where StyledSamples.dark(bitmap, x: 100...400, y: y...y) > 290 { rows += 1 }
            #expect(rows >= 2 && rows <= 4, "a 3 pt rule is 3 pixel rows at 1 px per pt: \(rows)")
        }

        @Test("A masthead prints its title, subtitle and counts on the first page, and the report has the paper's page count")
        func masthead() throws {
            let masthead = PrintMasthead(
                id: "m", title: "Stack Map Report", subtitle: "Scanned Dec 17", facts: [
                    PrintMastheadFact(label: "Packages", value: "105"), PrintMastheadFact(label: "Gaps", value: "36"),
                    PrintMastheadFact(label: "Untagged", value: "4")])
            let document = PrintDocument(title: "Stack Map", subtitle: "x", sections: [
                PrintSection(id: "s", title: "", blocks: [.masthead(masthead), Samples.table(id: "t", rows: 80)])])
            let printed = try PDFExporter(style: StyledSamples.style()).export(document, paper: StyledSamples.paper(.usLetter))
            let read = try ReadBack(printed.data)
            let first = try read.text(of: 0)
            #expect(first.contains("Stack Map Report") && first.contains("Scanned Dec 17"))
            #expect(first.contains("105") && first.contains("PACKAGES") && first.contains("36"))
            #expect(read.pageCount == printed.report.pageCount)
            #expect(read.occurrences(of: "Stack Map Report") == 1, "the masthead is on the first page only")
        }

        @Test("A group stays whole on one page when it fits, with the real measurer")
        func groupKept() throws {
            func detail(_ number: Int) -> PrintGroup {
                PrintGroup(id: "g\(number)", blocks: [
                    .heading(PrintHeading(id: "g\(number).h", text: "Gap \(Samples.token(number))", level: 3)),
                    .paragraphs(PrintParagraphs(id: "g\(number).p", paragraphs: [String(repeating: "Reasoning words. ", count: 25)])),
                    .keyValues(PrintKeyValues(id: "g\(number).kv", pairs: [PrintKeyValue(key: "State", value: "Open"),
                                                                           PrintKeyValue(key: "Builds on", value: "X")])),
                ])
            }
            let document = Samples.bare(.group(detail(0)), .group(detail(1)), .group(detail(2)), .group(detail(3)), .group(detail(4)),
                                        .group(detail(5)), .group(detail(6)))
            let paper = StyledSamples.paper(PaperSize.a5.portrait())
            let printed = try PDFExporter(style: StyledSamples.style()).export(document, paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount >= 2)
            for number in 0..<7 {
                let withHeading = (0..<read.pageCount).first { (try? read.text(of: $0))?.contains(Samples.token(number)) == true }
                let page = try #require(withHeading)
                let text = try read.text(of: page)
                #expect(text.contains("Reasoning words."), "gap \(number): its prose is on the page of its heading")
            }
            #expect(printed.report.splitGroups.isEmpty)
        }

        @Test("The async export with the new blocks equals the synchronous one, reports progress and can be cancelled")
        func asyncExport() async throws {
            let document = StyledSamples.cardDocument(count: 40)
            let exporter = PDFExporter(style: StyledSamples.style())
            let paper = StyledSamples.paper(.usLetter)
            let expected = try exporter.export(document, paper: paper)
            let actual = try await exporter.export(document, paper: paper, progress: nil)
            #expect(actual.report == expected.report)
            #expect(actual.pageCount == expected.pageCount)
            let task = Task { @MainActor in try await exporter.export(document, paper: paper, progress: nil) }
            task.cancel()
            let result = await task.result
            var cancelled = false
            if case .failure(let error) = result { cancelled = error is CancellationError }
            #expect(cancelled)
        }

        @Test("Nothing is below the 8 pt floor: a style with 8 pt labels does not scale a table below one")
        func floorHolds() throws {
            let style = StyledSamples.style()
            #expect(style.smallestContentSize >= 8)
            let exporter = PDFExporter(style: style)
            #expect(exporter.options.nominalTypeSize <= style.bodySize)
            #expect(abs(exporter.options.nominalTypeSize - style.smallestContentSize) < 1e-9)
        }
    }
}
#endif
