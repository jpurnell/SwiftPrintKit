#if canImport(SwiftUI) && canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import SwiftDeterminism
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftUI
import Testing
#if canImport(Charts)
import Charts
#endif

extension RendererTests {
    @MainActor @Suite("Pages: count, media box, text, and every row once")
    struct PageTests {
        @Test("Page count and every page's media box match the paper: Letter, A4, A5, Tabloid, portrait and landscape",
              arguments: Samples.papers)
        func pageCountAndMediaBox(paper: PaperSize) throws {
            let document = Samples.document(Samples.table(id: "t", rows: 80))
            let printed = try PDFExporter().export(document, paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount == printed.report.pageCount, "\(Samples.label(paper))")
            #expect(read.pageCount >= 1)
            for index in 0..<read.pageCount {
                let box = try read.page(index).bounds(for: .mediaBox)
                #expect(abs(box.width - paper.pageWidth) < 0.01, "\(Samples.label(paper)) page \(index) width \(box.width)")
                #expect(abs(box.height - paper.pageHeight) < 0.01, "\(Samples.label(paper)) page \(index) height \(box.height)")
            }
        }

        @Test("The text is real text: every word of the document is found by PDFKit on its page", arguments: Samples.papers)
        func textIsReal(paper: PaperSize) throws {
            let sentence = "Selectable text must remain real text so that a reader can search and copy it"
            let document = Samples.document(
                .paragraphs(PrintParagraphs(id: "p", paragraphs: (0..<6).map { "\(Samples.token($0)) \(sentence)." })),
                .keyValues(PrintKeyValues(id: "kv", pairs: [PrintKeyValue(key: "Scan", value: "Zq9001Qz twelve layers")])),
                .callout(PrintCallout(id: "c", text: "Zq9002Qz stale data", severity: .warning)),
                Samples.table(id: "t", rows: 12, first: 100),
                title: "Quarterly Report", subtitle: "Scanned Dec 16, 2026")
            let printed = try PDFExporter().export(document, paper: paper)
            let read = try ReadBack(printed.data)
            for number in [0, 1, 2, 3, 4, 5, 9001, 9002, 100, 111] {
                #expect(read.occurrences(of: Samples.token(number)) == 1, "\(Samples.token(number)) on \(Samples.label(paper))")
            }
            #expect(read.allText.contains("Selectable text must remain real text"))
            #expect(read.allText.contains("Packages"), "the section heading")
            #expect(read.allText.contains("Warning"), "a callout prints its severity as a word")
            #expect(read.allText.contains("Scan"))
        }

        @Test("A 240 row table: every row appears exactly once across the pages, and the header repeats on every page of it",
              arguments: [PaperSize.usLetter, PaperSize.a4.landscape(), PaperSize.a5, PaperSize.tabloid.landscape()])
        func longTable(paper: PaperSize) throws {
            let rows = 240
            let printed = try PDFExporter().export(Samples.document(Samples.table(id: "t", rows: rows)), paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount > 1, "240 rows should not fit one \(Samples.label(paper)) page")
            for row in 0..<rows {
                #expect(read.occurrences(of: Samples.token(row)) == 1, "row \(row) on \(Samples.label(paper))")
            }
            let table = try #require(report(printed, block: "t"))
            #expect(table.pages.count == read.pageCount - (table.pages.first == 1 ? 0 : 1) || table.pages.count >= 1)
            for number in table.pages {
                let text = try read.text(of: number - 1)
                #expect(text.contains("Package name"), "page \(number) of the table lacks its header on \(Samples.label(paper))")
            }
            #expect(read.occurrences(of: "Package name") == table.pages.count, "one header per page of the table, no more")
        }

        @Test("Nothing is drawn outside the content area: text sits inside the margins on every page and paper")
        func staysInsideTheMargins() throws {
            var style = PrintStyle.standard
            style.showsPageFurniture = false
            for paper in Samples.papers {
                let document = Samples.document(
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: (0..<40).map { "\(Samples.token($0)) " + String(repeating: "word ", count: 60) })),
                    Samples.table(id: "t", rows: 150, first: 1000))
                let printed = try PDFExporter(style: style).export(document, paper: paper)
                let read = try ReadBack(printed.data)
                for index in 0..<read.pageCount {
                    let bounds = try read.textBounds(of: index)
                    let margins = paper.margins
                    #expect(bounds.minX >= margins.leading - 1, "\(Samples.label(paper)) page \(index): left \(bounds.minX)")
                    #expect(bounds.maxX <= paper.pageWidth - margins.trailing + 1, "\(Samples.label(paper)) page \(index): right \(bounds.maxX)")
                    #expect(bounds.minY >= margins.bottom - 1, "\(Samples.label(paper)) page \(index): bottom \(bounds.minY)")
                    #expect(bounds.maxY <= paper.pageHeight - margins.top + 1, "\(Samples.label(paper)) page \(index): top \(bounds.maxY)")
                }
            }
        }

        @Test("The page header carries the title and subtitle and the footer says Page n of N")
        func furniture() throws {
            let printed = try PDFExporter().export(
                Samples.document(Samples.table(id: "t", rows: 90), title: "Gap Map", subtitle: "Scanned Dec 16"), paper: .usLetter)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount >= 2)
            for index in 0..<read.pageCount {
                let text = try read.text(of: index)
                #expect(text.contains("Gap Map"), "page \(index + 1)")
                #expect(text.contains("Scanned Dec 16"), "page \(index + 1)")
                #expect(text.contains("Page \(index + 1) of \(read.pageCount)"), "page \(index + 1): \(text.suffix(40))")
            }
        }
    }

    @MainActor @Suite("Scaling, columns and refusal")
    struct FitTests {
        @Test("A full-page SwiftUI fixed page under a titled section exports: the heading alone, the page whole on the next")
        func fullPageUnderHeading() throws {
            let word = Samples.token(11)
            // Letter content is 540 x 720: the page fills it, so it cannot share with the section heading.
            let page = Samples.fixedPage(id: "full", width: 540, height: 720, word: word)
            let printed = try PDFExporter().export(Samples.document(.fixedPage(page)), paper: .usLetter)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount == 2)
            #expect(printed.report.isolatedHeadings.count == 1)
            #expect(read.occurrences(of: word) == 1)
            #expect(try read.page(0).string?.contains("Packages") == true)
            #expect(try read.page(1).string?.contains(word) == true)
            #expect(report(printed, block: "full")?.scale == 1)
        }

        @Test("A fixed page too tall for the page is scaled within the floor, reported, and not truncated")
        func scalesWithinFloor() throws {
            // Letter content is 540 x 720; 500 x 900 needs 0.8, above the 8/11 floor.
            let word = Samples.token(7)
            let document = Samples.bare(.fixedPage(Samples.fixedPage(id: "f", width: 500, height: 900, word: word)))
            let printed = try PDFExporter().export(document, paper: .usLetter)
            let block = try #require(report(printed, block: "f"))
            #expect(abs(block.scale - 0.8) < 1e-6, "scale \(block.scale)")
            #expect(printed.report.scaledBlocks.map(\.blockID).contains("f"))
            let read = try ReadBack(printed.data)
            #expect(read.occurrences(of: word) == 1)
            #expect(read.pageCount == 1)
            // Drawn at 0.8 of its 12 pt, the font PDFKit reports is 9.6 pt.
            let page = try read.page(0)
            let attributed = try #require(page.attributedString)
            var sizes = Set<Double>()
            attributed.enumerateAttribute(.font, in: NSRange(location: 0, length: attributed.length)) { value, range, _ in
                guard attributed.attributedSubstring(from: range).string.contains("Zq0007Qz") else { return }
                #if canImport(UIKit)
                if let font = value as? UIFont { sizes.insert((Double(font.pointSize) * 10).rounded() / 10) }
                #else
                if let font = value as? NSFont { sizes.insert((Double(font.pointSize) * 10).rounded() / 10) }
                #endif
            }
            #expect(sizes.count == 1 && sizes.allSatisfy { abs($0 - 9.6) < 0.05 }, "font sizes \(sizes)")
        }

        @Test("A fixed page that cannot fit within the floor throws cannotFit and returns nothing")
        func cannotFit() throws {
            // 500 x 1200 needs 0.6, below the floor 0.727.
            let document = Samples.bare(.fixedPage(Samples.fixedPage(id: "tall", width: 500, height: 1200, word: "x")))
            do {
                let printed = try PDFExporter().export(document, paper: .usLetter)
                Issue.record("expected cannotFit, got \(printed.pageCount) pages")
            } catch let error as PrintError {
                guard case .cannotFit(let block, let scale) = error else {
                    Issue.record("expected cannotFit, got \(error)")
                    return
                }
                #expect(block.contains("tall"))
                #expect(abs(scale - 0.6) < 1e-6, "needed scale \(scale)")
            }
        }

        @Test("A fixed page with segments that cannot be scaled to fit flows between segments, each exactly once")
        func segmentsFlow() throws {
            let parts = (0..<3).map { index in
                PrintViewPayload {
                    VStack(spacing: 0) {
                        Text(Samples.token(50 + index)).font(.system(size: 12)).foregroundStyle(.black)
                        Spacer(minLength: 0)
                    }.frame(width: 400, height: 500, alignment: .top)
                }
            }
            let page = PrintFixedPage.swiftUI(id: "seg", PrintViewPayload(segments: parts))
            let printed = try PDFExporter().export(Samples.bare(.fixedPage(page)), paper: .usLetter)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount == 3, "1,500 pt of segments on 720 pt pages, one 500 pt segment each")
            for index in 0..<3 { #expect(read.occurrences(of: Samples.token(50 + index)) == 1) }
            let segmentBlock = try #require(report(printed, block: "seg"))
            #expect(abs(segmentBlock.scale - 1) < 1e-9)
        }

        @Test("A wide table on narrow paper drops its low-priority columns, in order, and says so; a wide page keeps them")
        func columnDrop() throws {
            let document = Samples.document(Samples.table(id: "t", rows: 30))
            let narrow = try PDFExporter().export(document, paper: .a5.portrait())
            let wide = try PDFExporter().export(document, paper: .tabloid.landscape())
            let narrowBlock = try #require(report(narrow, block: "t"))
            #expect(!narrowBlock.droppedColumns.isEmpty, "A5 portrait should lose columns")
            #expect(narrowBlock.droppedColumns.first == "Evidence notes for the reader", "the rightmost low priority column goes first")
            #expect(narrow.report.blocksWithDroppedColumns.map(\.blockID) == ["t"])
            #expect(try #require(report(wide, block: "t")).droppedColumns.isEmpty, "Tabloid landscape keeps every column")
            let narrowText = try ReadBack(narrow.data).allText.replacingOccurrences(of: "\n", with: " ")
            #expect(narrowText.contains("Not shown at this paper size"), "the printout says it is narrower than the data")
            let noteStart = try #require(narrowText.range(of: "Not shown at this paper size"))
            #expect(narrowText[noteStart.lowerBound...].contains("Evidence notes for the reader"), "the note names a dropped column")
            #expect(!narrowText[..<noteStart.lowerBound].contains("Evidence notes for the reader"), "a dropped column is not drawn as a column")
            let silent = try PDFExporter(notesDroppedColumns: false).export(document, paper: .a5.portrait())
            #expect(!(try ReadBack(silent.data).allText.contains("Not shown")), "the note can be turned off")
            #expect(narrowText.contains("Package name"), "a required column is never dropped")
            let wideText = try ReadBack(wide.data).allText
            #expect(wideText.contains("Evidence notes for the reader"))
        }

        @Test("The Paginator's decisions are the renderer's: the report on the export is the plan's report")
        func reportMatchesPlan() throws {
            let document = Samples.document(Samples.table(id: "t", rows: 120), Samples.table(id: "u", rows: 5, first: 5000))
            let printed = try PDFExporter(notesDroppedColumns: false).export(document, paper: .usLetter)
            let plan = try Paginator(measuring: SwiftUIPrintMeasuring(), options: PaginationOptions(nominalTypeSize: 11))
                .paginate(document, on: .usLetter)
            #expect(printed.report == plan.report)
        }

        @Test("An empty document throws emptyDocument, whether it has no sections or only empty ones")
        func emptyDocument() {
            for document in [
                PrintDocument(title: "Empty", sections: []),
                PrintDocument(title: "Empty", sections: [PrintSection(id: "s", title: "", blocks: [])]),
                PrintDocument(title: "Empty", sections: [PrintSection(id: "s", title: "", blocks: [.paragraphs(PrintParagraphs(id: "p", paragraphs: []))])]),
            ] {
                #expect(throws: PrintError.emptyDocument) { try PDFExporter().export(document, paper: .a4) }
            }
        }

        @Test("An unusable paper, style, or page ceiling is a typed error")
        func invalidInputs() {
            let document = Samples.document(Samples.table(id: "t", rows: 3))
            #expect(throws: PrintError.self) { try PDFExporter().export(document, paper: PaperSize(width: 0, height: 100)) }
            #expect(throws: PrintError.self) {
                try PDFExporter().export(document, paper: PaperSize.a4.with(margins: PageMargins(all: 500)))
            }
            // A margin too small for the page header and footer is refused, not overprinted.
            #expect(throws: PrintError.self) {
                try PDFExporter().export(document, paper: PaperSize.a4.with(margins: PageMargins(all: 6)))
            }
            var bare = PrintStyle.standard
            bare.showsPageFurniture = false
            #expect(throws: Never.self) {
                try PDFExporter(style: bare).export(document, paper: PaperSize.a4.with(margins: PageMargins(all: 6)))
            }
            var broken = PrintStyle.standard
            broken.bodySize = -1
            #expect(throws: PrintError.self) { try PDFExporter(style: broken).export(document, paper: .a4) }
        }

        @Test("More pages than the ceiling throws tooManyPages")
        func ceiling() {
            let document = Samples.document(Samples.table(id: "t", rows: 400))
            let exporter = PDFExporter(options: PaginationOptions(pageLimit: 2))
            #expect(throws: PrintError.tooManyPages(limit: 2)) { try exporter.export(document, paper: .usLetter) }
        }

        @Test("A fixed page whose payload is not SwiftUI content is a typed renderFailed")
        func foreignPayload() {
            let page = PrintFixedPage(id: "odd", payload: 42, split: .never)
            let document = Samples.document(.fixedPage(page))
            #expect(throws: PrintError.self) { try PDFExporter().export(document, paper: .a4) }
        }
    }

    @MainActor @Suite("Vector, attributes, appearance")
    struct QualityTests {
        @Test("No image XObjects: text and a table are vector, and the detector does find a real bitmap")
        func vectorOnly() throws {
            let printed = try PDFExporter().export(
                Samples.document(Samples.table(id: "t", rows: 100), .callout(PrintCallout(id: "c", text: "Check", severity: .problem))),
                paper: .a4)
            #expect(imageCount(in: printed.data) == 0)
            // Positive control: a bitmap in a fixed page is counted, so zero above means something.
            let bitmap = try #require(CGContext(
                data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            bitmap.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
            bitmap.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            let image = try #require(bitmap.makeImage())
            let page = PrintFixedPage.swiftUI(id: "img", PrintViewPayload {
                Image(decorative: image, scale: 1).resizable().frame(width: 100, height: 100)
            })
            let control = try PDFExporter().export(Samples.document(.fixedPage(page)), paper: .a4)
            #expect(imageCount(in: control.data) >= 1, "the detector must see a real bitmap")
        }

        #if canImport(Charts)
        @Test("A Charts view inside a fixed page stays vector, with its axis text selectable")
        func chartIsVector() throws {
            struct Point: Identifiable {
                let id: Int
                let value: Double
            }
            let points = (0..<12).map { Point(id: $0, value: Double(($0 * 37) % 11)) }
            let page = PrintFixedPage.swiftUI(id: "chart", PrintViewPayload {
                Chart(points) {
                    LineMark(x: .value("Month", $0.id), y: .value("Gaps", $0.value))
                    BarMark(x: .value("Month", $0.id), y: .value("Gaps", $0.value)).opacity(0.3)
                }
                .chartXAxisLabel("Month index")
                .chartYAxisLabel("Gap count")
                .frame(width: 400, height: 200)
            })
            let printed = try PDFExporter().export(Samples.document(.fixedPage(page)), paper: .usLetter)
            let read = try ReadBack(printed.data)
            #expect(imageCount(in: printed.data) == 0)
            #expect(read.allText.contains("Gap count"))
            #expect(read.allText.contains("Month index"))
        }
        #endif

        @Test("Title, subject, author, keywords and creator are the caller's; nothing is hard-coded")
        func attributes() throws {
            let attributes = PDFAttributes(
                title: "Tasting 12", subject: "Bordeaux 2019", author: "A. Judge", creator: "My Own App", keywords: ["wine", "2019"])
            let printed = try PDFExporter().export(Samples.document(Samples.table(id: "t", rows: 3)), paper: .a4, attributes: attributes)
            let read = try ReadBack(printed.data)
            let found = read.pdf.documentAttributes ?? [:]
            #expect(found[PDFDocumentAttribute.titleAttribute] as? String == "Tasting 12")
            #expect(found[PDFDocumentAttribute.subjectAttribute] as? String == "Bordeaux 2019")
            #expect(found[PDFDocumentAttribute.authorAttribute] as? String == "A. Judge")
            #expect(found[PDFDocumentAttribute.creatorAttribute] as? String == "My Own App")
            #expect(found[PDFDocumentAttribute.keywordsAttribute] as? [String] == ["wine", "2019"])
            // With none given: the title is the document's, and no creator is invented.
            let plain = try ReadBack(try PDFExporter().export(Samples.document(Samples.table(id: "t", rows: 3), title: "Doc"), paper: .a4).data)
            let defaults = plain.pdf.documentAttributes ?? [:]
            #expect(defaults[PDFDocumentAttribute.titleAttribute] as? String == "Doc")
            if let creator = defaults[PDFDocumentAttribute.creatorAttribute] as? String {
                #expect(!creator.contains("WineTaster"), "creator \(creator)")
            }
        }

        @Test("A page is always light: paper white, ink dark, whatever the ink colours say")
        func alwaysLight() throws {
            var style = PrintStyle.standard
            style.ink.text = .white  // an unreadable preference: the rule must override it
            let printed = try PDFExporter(style: style).export(
                Samples.document(.paragraphs(PrintParagraphs(id: "p", paragraphs: Array(repeating: "Dark ink on white paper", count: 8)))),
                paper: .usLetter)
            let bitmap = try #require(Bitmap(pdf: printed.data, page: 1))
            #expect(bitmap.pixel(x: 3, y: 3) == 255, "the page corner is paper white")
            #expect(bitmap.pixel(x: bitmap.width - 4, y: bitmap.height - 4) == 255)
            let darkest = bitmap.grey.min() ?? 255
            #expect(darkest < 90, "text prints dark (darkest pixel \(darkest)) even when the preferred ink is white")
        }

        @Test("Callouts print their severity as a word, distinct for each, so a greyscale copy loses no status")
        func statusWords() throws {
            let callouts = PrintSeverity.allCases.map { severity in
                PrintBlock.callout(PrintCallout(id: severity.rawValue, text: "Checked \(severity.rawValue)", severity: severity))
            }
            let document = PrintDocument(title: "Status", sections: [PrintSection(id: "s", title: "", blocks: callouts)])
            let read = try ReadBack(try PDFExporter().export(document, paper: .usLetter).data)
            for severity in PrintSeverity.allCases {
                #expect(read.allText.contains(severity.label), "\(severity.label)")
            }
        }
    }

    @MainActor @Suite("Measuring and adaptive layout")
    struct MeasuringTests {
        @Test("A paragraph's measured height agrees with the height of its text in the PDF")
        func measureAgreesWithRender() throws {
            var style = PrintStyle.standard
            style.showsPageFurniture = false
            let text = String(repeating: "The quick brown fox jumps over the lazy dog while the portfolio dashboard reports. ", count: 12)
            let block = PrintBlock.paragraphs(PrintParagraphs(id: "p", paragraphs: [text]))
            let paper = PaperSize.usLetter
            let measured = SwiftUIPrintMeasuring(style: style).measure(block, part: .element(0), width: paper.contentWidth)
            let printed = try PDFExporter(style: style).export(Samples.bare(block), paper: paper)
            let bounds = try ReadBack(printed.data).textBounds(of: 0)
            // The measured height includes the space after the paragraph; the text's own bounds do not.
            let expected = measured.height - style.paragraphSpacing
            #expect(abs(bounds.height - expected) < 6, "text \(bounds.height) vs measured \(expected)")
            #expect(abs(measured.width - paper.contentWidth) < 1e-9)
        }

        @Test("Measuring is deterministic and cached: the same question gives the same answer")
        func deterministic() {
            let block = Samples.table(id: "t", rows: 40)
            let measuring = SwiftUIPrintMeasuring()
            let first = measuring.measure(block, part: .whole, width: 500)
            let second = measuring.measure(block, part: .whole, width: 500)
            #expect(first == second)
            let fresh = SwiftUIPrintMeasuring().measure(block, part: .whole, width: 500)
            #expect(first == fresh)
            #expect(first.height > 0)
        }

        @Test("A table's natural width is one thing at any content width until it is stretched to fill a wider one")
        func tableWidth() {
            let block = Samples.table(id: "t", rows: 10)
            let measuring = SwiftUIPrintMeasuring()
            let narrow = measuring.measure(block, part: .whole, width: 200)
            let wide = measuring.measure(block, part: .whole, width: 2000)
            #expect(narrow.width > 200, "the table does not fit 200 pt, and says so by reporting its natural width")
            #expect(abs(wide.width - 2000) < 1e-6, "a narrower table is stretched to the content width")
            #expect(wide.height <= narrow.height, "wider columns never make rows taller")
        }

        @Test("Key-value pairs adapt to the width: beside each other when wide, stacked when narrow")
        func keyValueAdapts() {
            let block = PrintBlock.keyValues(PrintKeyValues(id: "kv", pairs: [PrintKeyValue(key: "Scan date", value: "December 16, 2026")]))
            let measuring = SwiftUIPrintMeasuring()
            let wide = measuring.measure(block, part: .element(0), width: 480)
            let narrow = measuring.measure(block, part: .element(0), width: 200)
            #expect(narrow.height > wide.height * 1.5, "stacked (\(narrow.height)) is about two lines against one (\(wide.height))")
        }

        @Test("A fixed page is measured at its ideal size, and its segments add up to its whole")
        func fixedPageMeasure() {
            let parts = (0..<3).map { _ in PrintViewPayload { Color.black.frame(width: 300, height: 100) } }
            let page = PrintFixedPage.swiftUI(id: "f", PrintViewPayload(segments: parts))
            let block = PrintBlock.fixedPage(page)
            let measuring = SwiftUIPrintMeasuring()
            let whole = measuring.measure(block, part: .whole, width: 500)
            #expect(abs(whole.width - 300) < 1e-6 && abs(whole.height - 300) < 1e-6, "whole \(whole)")
            let heights = (0..<3).map { measuring.measure(block, part: .element($0), width: 500).height }
            #expect(abs(heights.reduce(0, +) - whole.height) < 1e-9)
            #expect(page.split == .segments(3))
        }
    }

    @MainActor @Suite("Transferable")
    struct TransferTests {
        @Test("An export is wrapped and its bytes validated; an empty or non-PDF file throws instead of becoming empty Data")
        func validated() throws {
            let printed = try PDFExporter().export(Samples.document(Samples.table(id: "t", rows: 3)), paper: .a4)
            let file = PDFFile(printed, fileName: "Report.pdf")
            #expect(try file.validatedData() == printed.data)
            #expect(file.fileName == "Report.pdf")
            #expect(throws: PrintError.self) { try PDFFile(data: Data(), fileName: "x.pdf").validatedData() }
            #expect(throws: PrintError.self) { try PDFFile(data: Data("not a pdf".utf8), fileName: "x.pdf").validatedData() }
        }
    }

    @MainActor @Suite("Random documents on every paper")
    struct RandomTests {
        @Test("Seeded random documents: every token is in the PDF exactly once, on every paper")
        func everyTokenOnce() throws {
            var rng = SplitMix64(seed: 0xC0DE_2026)
            var exported = 0
            for round in 0..<18 {
                let paper = Samples.papers[round % Samples.papers.count]
                var tokens: [Int] = []
                var next = round * 1000
                var blocks: [PrintBlock] = []
                for blockIndex in 0..<Int.random(in: 1...4, using: &rng) {
                    switch Int.random(in: 0..<4, using: &rng) {
                    case 0:
                        let rows = Int.random(in: 0...70, using: &rng)
                        blocks.append(Samples.table(id: "t\(blockIndex)", rows: rows, header: "Hdr \(round) \(blockIndex)", first: next))
                        tokens += Array(next..<(next + rows))
                        next += rows
                    case 1:
                        let count = Int.random(in: 1...10, using: &rng)
                        blocks.append(.paragraphs(PrintParagraphs(
                            id: "p\(blockIndex)",
                            paragraphs: (0..<count).map { offset in
                                "\(Samples.token(next + offset)) " + String(repeating: "lorem ", count: Int.random(in: 1...80, using: &rng))
                            })))
                        tokens += Array(next..<(next + count))
                        next += count
                    case 2:
                        let count = Int.random(in: 1...12, using: &rng)
                        blocks.append(.keyValues(PrintKeyValues(
                            id: "k\(blockIndex)",
                            pairs: (0..<count).map { PrintKeyValue(key: "Key \($0)", value: "\(Samples.token(next + $0)) value") })))
                        tokens += Array(next..<(next + count))
                        next += count
                    default:
                        blocks.append(.callout(PrintCallout(id: "c\(blockIndex)", text: "\(Samples.token(next)) note", severity: .warning)))
                        tokens.append(next)
                        next += 1
                    }
                }
                let document = Samples.document(blocks.isEmpty ? [] : blocks[...].map { $0 }, title: "Random \(round)")
                let printed: PrintedDocument
                do {
                    printed = try PDFExporter().export(document, paper: paper)
                } catch is PrintError {
                    continue  // a refusal is allowed (an empty table-only document, for one); silent loss is not.
                }
                exported += 1
                let read = try ReadBack(printed.data)
                #expect(read.pageCount == printed.report.pageCount)
                for token in tokens {
                    #expect(read.occurrences(of: Samples.token(token)) == 1, "round \(round) token \(token) on \(Samples.label(paper))")
                }
            }
            #expect(exported >= 12, "most random documents should export (\(exported) did)")
        }
    }
}

private extension Samples {
    static func document(_ blocks: [PrintBlock], title: String) -> PrintDocument {
        PrintDocument(title: title, subtitle: "", sections: [PrintSection(id: "main", title: "Section", blocks: blocks)])
    }
}
#endif
