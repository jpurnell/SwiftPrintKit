#if canImport(SwiftUI) && canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import SwiftDeterminism
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftUI
import Testing

extension RendererTests {
    @MainActor @Suite("A paragraph too long for a page")
    struct LongParagraphTests {
        static let vocabulary = [
            "ledger", "closes", "quarter", "balance", "carried", "forward", "audit", "trail", "evidence", "kept", "reader",
            "margin", "legible", "sentence", "boundary", "never", "lost", "repeated",
        ]

        /// About `characters` of seeded prose with a unique token roughly every 12 words, so each stretch of it can be found.
        static func prose(characters: Int, seed: UInt64) -> (text: String, tokens: [String]) {
            var rng = SplitMix64(seed: seed)
            var words: [String] = []
            var tokens: [String] = []
            var length = 0
            var sentence = 0
            while length < characters {
                if words.count % 12 == 0 {
                    let token = Samples.token(tokens.count)
                    tokens.append(token)
                    words.append(token)
                    length += token.count + 1
                    continue
                }
                var word = vocabulary[Int.random(in: 0..<vocabulary.count, using: &rng)]
                sentence += 1
                if sentence >= Int.random(in: 6...14, using: &rng) {
                    word += "."
                    sentence = 0
                }
                words.append(word)
                length += word.count + 1
            }
            return (words.joined(separator: " "), tokens)
        }

        private func words(_ text: String) -> [String] {
            text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
        }

        @Test("3,000 characters on A5: a real PDF, every word extractable in order, pages match the report, later pages marked")
        func a5() throws {
            let (text, tokens) = Self.prose(characters: 3_000, seed: 0xA5_3000)
            var style = PrintStyle.standard
            style.showsPageFurniture = false
            let document = Samples.bare(.paragraphs(PrintParagraphs(id: "p", paragraphs: [text])))
            let printed = try PDFExporter(style: style).export(document, paper: .a5)
            let read = try ReadBack(printed.data)

            #expect(printed.report.splitParagraphs.map(\.blockID) == ["p"])
            let block = try #require(report(printed, block: "p"))
            #expect(block.splitParagraphCount == 1)
            #expect(read.pageCount == printed.report.pageCount)
            #expect(read.pageCount >= 2, "3,000 characters cannot fit one A5 page")
            #expect(block.pages == Array(1...read.pageCount))

            // Nothing lost, nothing repeated: the PDF's words, without the markers, are the paragraph's words, in order.
            let extracted = words(read.allText).filter { $0 != "(continued)" && $0 != "(continued" && $0 != "continued)" }
            #expect(extracted == words(text))
            for token in tokens { #expect(read.occurrences(of: token) == 1, "\(token)") }

            // The marker is on every page but the first, once, and nowhere else.
            #expect(try !read.text(of: 0).contains("continued"))
            for index in 1..<read.pageCount {
                #expect(try read.text(of: index).components(separatedBy: "continued").count - 1 == 1, "page \(index + 1)")
            }
        }

        @Test("20,000 characters on A5, Letter and A3 landscape: every token once and the page count matches",
              arguments: [PaperSize.a5, PaperSize.usLetter, PaperSize.a3.landscape()])
        func longer(paper: PaperSize) throws {
            let (text, tokens) = Self.prose(characters: 20_000, seed: 0x20_000)
            let document = Samples.bare(.paragraphs(PrintParagraphs(id: "p", paragraphs: [text])))
            let printed = try PDFExporter().export(document, paper: paper)
            let read = try ReadBack(printed.data)
            #expect(read.pageCount == printed.report.pageCount, "\(Samples.label(paper))")
            #expect(read.pageCount > 1)
            for token in tokens { #expect(read.occurrences(of: token) == 1, "\(token) on \(Samples.label(paper))") }
        }

        @Test("Text stays inside the content area on a split paragraph")
        func staysInside() throws {
            let (text, _) = Self.prose(characters: 6_000, seed: 0x1_5100)
            var style = PrintStyle.standard
            style.showsPageFurniture = false
            let paper = PaperSize.a5
            let printed = try PDFExporter(style: style).export(
                Samples.bare(.paragraphs(PrintParagraphs(id: "p", paragraphs: [text]))), paper: paper)
            let read = try ReadBack(printed.data)
            for index in 0..<read.pageCount {
                let bounds = try read.textBounds(of: index)
                #expect(bounds.minX >= paper.margins.leading - 1, "page \(index + 1) left \(bounds.minX)")
                #expect(bounds.maxX <= paper.pageWidth - paper.margins.trailing + 1, "page \(index + 1) right \(bounds.maxX)")
                #expect(bounds.minY >= paper.margins.bottom - 1, "page \(index + 1) bottom \(bounds.minY)")
                #expect(bounds.maxY <= paper.pageHeight - paper.margins.top + 1, "page \(index + 1) top \(bounds.maxY)")
            }
        }
    }
}
#endif
