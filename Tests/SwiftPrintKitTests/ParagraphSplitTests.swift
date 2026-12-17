import Foundation
import SwiftDeterminism
import Testing
@testable import SwiftPrintKit

/// The numbers are worked from `FixedPrintMeasuring`'s defaults (6 pt per character, 14 pt per line), the default margins (36 pt)
/// and the default options (11 pt nominal, 8 pt floor, 8 pt spacing, a 12 pt continuation marker).
///
/// A5 portrait content is 347.53 x 523.28: 57 characters and 37 lines (518 pt) a page. Letter portrait is 540 x 720: 90
/// characters, 51 lines (714 pt).
enum SplitSupport {
    static let vocabulary = [
        "the", "ledger", "closes", "quarter", "balance", "carried", "forward", "audit", "trail", "evidence", "kept", "reader",
        "page", "margin", "scale", "floor", "legible", "sentence", "boundary", "never", "lost", "or", "repeated", "a", "of", "to",
    ]

    /// Seeded prose: sentences of 4 to 18 words, each ending in a full stop, a question mark or an exclamation mark.
    static func prose(characters target: Int, _ rng: inout SplitMix64) -> String {
        var text = ""
        while text.count < target {
            let words = (0..<Int.random(in: 4...18, using: &rng)).map { _ in vocabulary[Int.random(in: 0..<vocabulary.count, using: &rng)] }
            var sentence = words.joined(separator: " ")
            sentence += [".", ".", ".", "?", "!"][Int.random(in: 0..<5, using: &rng)]
            text += (text.isEmpty ? "" : " ") + sentence
        }
        return String(text.prefix(target))
    }

    /// What each paragraph of `block` reads as once its slices are put back together, from the plan alone.
    static func reassemble(_ plan: PrintPlan, block id: String, in document: PrintDocument) -> [Int: String] {
        var result: [Int: String] = [:]
        for section in document.sections {
            for block in section.blocks {
                guard case .paragraphs(let value) = block, value.id == id else { continue }
                for placement in plan.pages.flatMap(\.placements) where placement.blockID == id {
                    for index in placement.elements {
                        result[index, default: ""] += value.text(at: index, characters: placement.textRange)
                    }
                }
            }
        }
        return result
    }

    static func page(_ text: String, id: String = "p") -> PrintDocument {
        Fixtures.document(.paragraphs(PrintParagraphs(id: id, paragraphs: [text])))
    }

    static func chunks(_ plan: PrintPlan, block id: String = "p") -> [PrintPlacement] {
        plan.pages.flatMap(\.placements).filter { $0.blockID == id }
    }

    /// The height of `text` as the fixed measurer lays it out in `width`.
    static func height(_ text: String, width: Double, measuring: FixedPrintMeasuring = FixedPrintMeasuring()) -> Double {
        let block = PrintBlock.paragraphs(PrintParagraphs(id: "probe", paragraphs: [text.trimmingTrailing()]))
        return measuring.measure(block, part: .element(0), width: width).height
    }
}

extension String {
    func trimmingTrailing() -> String {
        var copy = self
        while let last = copy.last, last.isWhitespace { copy.removeLast() }
        return copy
    }
}

extension AllTests {
    @Suite("Paragraph splitting")
    struct ParagraphSplitTests {
        static let papers: [PaperSize] = [PaperSize.a5.portrait(), .usLetter, PaperSize.a3.portrait(), PaperSize.a5.landscape()]

        @Test("3,000 and 20,000 characters on A5, Letter and A3: every character once, in order; every chunk fits",
              arguments: [3_000, 20_000], Self.papers)
        func reassembles(length: Int, paper: PaperSize) throws {
            var rng = SplitMix64(seed: 0x5917_2026 &+ UInt64(length))
            let text = SplitSupport.prose(characters: length, &rng)
            let document = SplitSupport.page(text)
            let plan = try Fixtures.paginator().paginate(document, on: paper)
            let label = "\(paper.name) \(paper.orientation) \(length)"
            #expect(SplitSupport.reassemble(plan, block: "p", in: document)[0] == text, "\(label)")
            let chunks = SplitSupport.chunks(plan)
            var next = 0
            for chunk in chunks {
                let range = chunk.textRange ?? 0..<text.count
                #expect(range.lowerBound == next, "\(label): gap or overlap before \(range)")
                next = range.upperBound
                #expect(chunk.height <= paper.contentHeight + 1e-9, "\(label): chunk of \(range) is \(chunk.height) pt")
                #expect(chunk.elements == 0..<1)
            }
            #expect(next == text.count, "\(label): the text ends at \(next) of \(text.count)")
            for page in plan.pages { #expect(page.usedHeight <= paper.contentHeight + 1e-9, "\(label) page \(page.number)") }
        }

        @Test("A paragraph that needs more than one page on A5 is split, and the report says so")
        func a5Splits() throws {
            var rng = SplitMix64(seed: 0xA5)
            let text = SplitSupport.prose(characters: 3_000, &rng)
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: PaperSize.a5.portrait())
            // 3,000 characters at 57 a line is 53 lines (742 pt) against 523.28: below the floor scale, so it splits.
            #expect(plan.pages.count >= 2)
            let report = try #require(plan.report.blocks.first)
            #expect(report.splitParagraphCount == 1)
            #expect(plan.report.splitParagraphs.map(\.blockID) == ["p"])
            #expect(report.pages == Array(1...plan.pages.count))
            #expect(report.scale == 1, "a split paragraph is not also shrunk")
            #expect(report.hardBrokenWordCount == 0)
        }

        @Test("A paragraph that fits one page, or that scales within the floor, is not split")
        func shortParagraphUntouched() throws {
            var rng = SplitMix64(seed: 0xF17)
            let text = SplitSupport.prose(characters: 3_000, &rng)
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: .usLetter)  // 34 lines, 476 pt
            #expect(plan.pages.count == 1)
            #expect(plan.report.splitParagraphs.isEmpty)
            #expect(SplitSupport.chunks(plan).first?.textRange == nil)

            // 800 pt against 720: scales to 0.9, which is within the floor, so it scales instead.
            let measuring = FixedPrintMeasuring(elementHeights: ["p": [800]])
            let scaled = try Fixtures.paginator(measuring).paginate(SplitSupport.page("x"), on: .usLetter)
            #expect(scaled.report.splitParagraphs.isEmpty)
            let scaledReport = try #require(scaled.report.blocks.first)
            #expect(abs(scaledReport.scale - 0.9) < 1e-9)
        }

        @Test("Chunks break at sentence ends when a sentence end is in reach")
        func sentenceBoundaries() throws {
            var rng = SplitMix64(seed: 0x5E47)
            let text = SplitSupport.prose(characters: 6_000, &rng)
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: PaperSize.a5.portrait())
            let chunks = SplitSupport.chunks(plan)
            let characters = Array(text)
            #expect(chunks.count > 2)
            for chunk in chunks.dropLast() {
                let end = try #require(chunk.textRange).upperBound
                #expect(!chunk.endsMidWord)
                // The text before the break ends a sentence, with the white space that follows it.
                var cursor = end - 1
                while cursor > 0, characters[cursor].isWhitespace { cursor -= 1 }
                #expect(".?!".contains(characters[cursor]), "a break at \(end) is not after a sentence end: …\(String(characters[max(0, end - 12)..<end]))")
            }
        }

        @Test("Without sentence ends, chunks break at word boundaries, never mid-word")
        func wordBoundaries() throws {
            var rng = SplitMix64(seed: 0x70AD)
            let words = (0..<3_000).map { _ in SplitSupport.vocabulary[Int.random(in: 0..<SplitSupport.vocabulary.count, using: &rng)] }
            let text = words.joined(separator: " ")
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: PaperSize.a5.portrait())
            let characters = Array(text)
            let chunks = SplitSupport.chunks(plan)
            #expect(chunks.count > 2)
            for chunk in chunks.dropLast() {
                let end = try #require(chunk.textRange).upperBound
                #expect(characters[end - 1].isWhitespace, "a break at \(end) is inside a word")
                #expect(!chunk.endsMidWord)
            }
            #expect(plan.report.blocksWithHardBrokenWords.isEmpty)
            #expect(SplitSupport.reassemble(plan, block: "p", in: SplitSupport.page(text))[0] == text)
        }

        @Test("A word longer than a line is hard-broken, the report says so, and no character is lost")
        func hardBreak() throws {
            // 5,000 characters, no white space: 57 to a line on A5, so the word cannot be wrapped at all.
            let text = String(repeating: "abcdefghij", count: 500)
            let document = SplitSupport.page(text)
            let plan = try Fixtures.paginator().paginate(document, on: PaperSize.a5.portrait())
            #expect(plan.pages.count >= 2)
            #expect(SplitSupport.reassemble(plan, block: "p", in: document)[0] == text)
            let chunks = SplitSupport.chunks(plan)
            #expect(chunks.dropLast().allSatisfy { $0.endsMidWord })
            let report = try #require(plan.report.blocks.first)
            #expect(report.hardBrokenWordCount == chunks.count - 1)
            #expect(plan.report.blocksWithHardBrokenWords.map(\.blockID) == ["p"])
        }

        @Test("Widows and orphans: no chunk is shorter than two lines unless the paragraph is")
        func twoLineMinimum() throws {
            let measuring = FixedPrintMeasuring()
            for seed in 0..<12 {
                var rng = SplitMix64(seed: 0x01F4 &+ UInt64(seed))
                let paper = Self.papers[seed % Self.papers.count]
                let text = SplitSupport.prose(characters: Int.random(in: 2_500...9_000, using: &rng), &rng)
                let plan = try Fixtures.paginator(measuring).paginate(SplitSupport.page(text), on: paper)
                let characters = Array(text)
                for chunk in SplitSupport.chunks(plan) {
                    guard let range = chunk.textRange else { continue }
                    let shown = String(characters[range])
                    let lines = SplitSupport.height(shown, width: paper.contentWidth) / measuring.lineHeight
                    #expect(lines >= 2 - 1e-9, "seed \(seed) \(paper.name): a chunk of \(range) is \(lines) line(s)")
                }
            }
        }

        @Test("Later chunks reserve the continuation marker; the first does not")
        func markers() throws {
            var rng = SplitMix64(seed: 0xC0C0)
            let text = SplitSupport.prose(characters: 5_000, &rng)
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: PaperSize.a5.portrait())
            let chunks = SplitSupport.chunks(plan)
            #expect(chunks.first?.continuationMarkerHeight == 0)
            #expect(chunks.first?.continuesParagraph == false)
            for chunk in chunks.dropFirst() {
                #expect(chunk.continuationMarkerHeight == 12)
                #expect(chunk.continuesParagraph)
                let range = try #require(chunk.textRange)
                let shown = String(Array(text)[range])
                let shownHeight = SplitSupport.height(shown, width: PaperSize.a5.portrait().contentWidth)
                #expect(abs(chunk.height - (shownHeight + 12)) < 1e-9)
            }
        }

        @Test("Paragraphs around a split one are placed whole, in order, and the split one starts where the page has room")
        func neighbours() throws {
            var rng = SplitMix64(seed: 0xBEE5)
            let long = SplitSupport.prose(characters: 4_000, &rng)
            let paragraphs = ["First paragraph.", long, "Last paragraph."]
            let document = Fixtures.document(.paragraphs(PrintParagraphs(id: "p", paragraphs: paragraphs)))
            let plan = try Fixtures.paginator().paginate(document, on: PaperSize.a5.portrait())
            let rebuilt = SplitSupport.reassemble(plan, block: "p", in: document)
            #expect(rebuilt == [0: paragraphs[0], 1: paragraphs[1], 2: paragraphs[2]])
            let first = try #require(plan.pages.first?.placements.first)
            #expect(first.elements.lowerBound == 0)
            #expect(plan.pages[0].placements.count == 2, "the long paragraph begins on the first page, under the short one")
        }

        @Test("A heading before a long paragraph is not left alone: the paragraph's first chunk shares the page")
        func headingStaysWithFirstChunk() throws {
            var rng = SplitMix64(seed: 0x4EAD)
            let document = PrintDocument(title: "D", sections: [PrintSection(
                id: "s", title: "Notes",
                blocks: [.paragraphs(PrintParagraphs(id: "p", paragraphs: [SplitSupport.prose(characters: 4_000, &rng)]))])])
            let plan = try Fixtures.paginator().paginate(document, on: PaperSize.a5.portrait())
            #expect(plan.pages[0].placements.map(\.blockID) == ["s#title", "p"])
            #expect(plan.report.isolatedHeadings.isEmpty)
        }

        @Test("A heading is never the last thing on a page, and a heading that cannot share still stands alone")
        func isolatedHeadingIntact() throws {
            // A callout that needs a whole page keeps the existing isolated-heading behaviour next to a split paragraph.
            let measuring = FixedPrintMeasuring(wholeSizes: ["c": PrintSize(width: 300, height: 700)])
            var rng = SplitMix64(seed: 0x1501)
            let document = PrintDocument(title: "D", sections: [
                PrintSection(id: "a", title: "Prose", blocks: [
                    .paragraphs(PrintParagraphs(id: "p", paragraphs: [SplitSupport.prose(characters: 9_000, &rng)]))]),
                PrintSection(id: "b", title: "Big", blocks: [.callout(PrintCallout(id: "c", text: "x"))]),
            ])
            let plan = try Fixtures.paginator(measuring).paginate(document, on: .usLetter)
            #expect(plan.report.isolatedHeadings.map(\.blockID) == ["b#title"])
            for (index, page) in plan.pages.enumerated() where index < plan.pages.count - 1 {
                guard let last = page.placements.last, last.kind == "heading" else { continue }
                #expect(plan.report.isolatedHeadings.map(\.blockID).contains(last.blockID))
            }
        }

        @Test("If not even one line fits a page, it still throws cannotFit")
        func oneLineCannotFit() throws {
            let tiny = PaperSize(width: 200, height: 100, margins: PageMargins(all: 45))  // 110 x 10 pt content
            var rng = SplitMix64(seed: 0x71)
            let error = Fixtures.failure {
                try Fixtures.paginator().paginate(SplitSupport.page(SplitSupport.prose(characters: 2_000, &rng)), on: tiny)
            }
            let failure = try #require(error)
            guard case .cannotFit = failure else {
                Issue.record("expected cannotFit, got \(failure)")
                return
            }
            #expect(failure != .emptyDocument)
        }

        @Test("A marker that leaves no room for a line is refused rather than looping")
        func markerTooTall() throws {
            var rng = SplitMix64(seed: 0x72)
            let options = PaginationOptions(continuationMarkerHeight: 600)
            let error = Fixtures.failure {
                try Fixtures.paginator(options: options).paginate(
                    SplitSupport.page(SplitSupport.prose(characters: 6_000, &rng)), on: PaperSize.a5.portrait())
            }
            let failure = try #require(error)
            guard case .cannotFit = failure else {
                Issue.record("expected cannotFit, got \(failure)")
                return
            }
            #expect(failure != .emptyDocument)
        }

        @Test("Too many pages still throws tooManyPages for a very long paragraph")
        func pageLimit() {
            var rng = SplitMix64(seed: 0x73)
            let options = PaginationOptions(pageLimit: 3)
            let error = Fixtures.failure {
                try Fixtures.paginator(options: options).paginate(
                    SplitSupport.page(SplitSupport.prose(characters: 20_000, &rng)), on: PaperSize.a5.portrait())
            }
            #expect(error == .tooManyPages(limit: 3))
        }

        @Test("Seeded property: 150 random paragraphs, papers and measurers: nothing lost or repeated, everything fits, breaks are clean")
        func property() throws {
            var rng = SplitMix64(seed: 0x9709_2026)
            var split = 0
            for round in 0..<150 {
                let paper = Fixtures.papers[round % Fixtures.papers.count]
                let measuring = FixedPrintMeasuring(
                    characterWidth: Double.random(in: 5...8, using: &rng), lineHeight: Double.random(in: 11...18, using: &rng))
                let length = Int.random(in: 1...22_000, using: &rng)
                let text = SplitSupport.prose(characters: length, &rng)
                let paragraphs = [text, SplitSupport.prose(characters: Int.random(in: 1...300, using: &rng), &rng)]
                let document = Fixtures.document(.paragraphs(PrintParagraphs(id: "p", paragraphs: paragraphs)))
                let plan: PrintPlan
                do {
                    plan = try Fixtures.paginator(measuring).paginate(document, on: paper)
                } catch is PrintError {
                    continue
                }
                let label = "round \(round) \(paper.name) \(paper.orientation) \(length) chars"
                let rebuilt = SplitSupport.reassemble(plan, block: "p", in: document)
                #expect(rebuilt[0] == paragraphs[0], "\(label)")
                #expect(rebuilt[1] == paragraphs[1], "\(label)")
                let chunks = SplitSupport.chunks(plan).filter { $0.elements.contains(0) }
                if chunks.contains(where: { $0.textRange != nil }) { split += 1 }
                let characters = Array(text)
                for chunk in chunks {
                    #expect(chunk.height <= paper.contentHeight + 1e-9, "\(label)")
                    guard let range = chunk.textRange, range.upperBound < characters.count else { continue }
                    #expect(characters[range.upperBound - 1].isWhitespace || chunk.endsMidWord, "\(label): mid-word break at \(range.upperBound)")
                }
                for page in plan.pages { #expect(page.usedHeight <= paper.contentHeight + 1e-9, "\(label)") }
            }
            #expect(split > 30, "the generator should split often (split \(split))")
        }
    }
}
