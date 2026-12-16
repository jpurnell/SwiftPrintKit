import Foundation
import Testing
@testable import SwiftPrintKit

extension AllTests {
    @Suite("PaperSize")
    struct PaperSizeTests {
        @Test("Presets have their standard point sizes and the content area is the page minus the margins")
        func presets() {
            #expect(PaperSize.usLetter.contentWidth == 540)
            #expect(PaperSize.usLetter.contentHeight == 720)
            #expect(PaperSize.legal.contentHeight == 1008 - 72)
            #expect(PaperSize.tabloid.contentWidth == 792 - 72)
            #expect(abs(PaperSize.a4.contentWidth - (595.28 - 72)) < 1e-9)
            #expect(abs(PaperSize.a4.contentHeight - (841.89 - 72)) < 1e-9)
            #expect(abs(PaperSize.a3.pageHeight - 1190.55) < 1e-9)
            #expect(abs(PaperSize.a5.pageWidth - 419.53) < 1e-9)
        }

        @Test("Landscape swaps width and height; portrait swaps back")
        func orientation() {
            let landscape = PaperSize.usLetter.landscape()
            #expect(landscape.pageWidth == 792)
            #expect(landscape.pageHeight == 612)
            #expect(landscape.contentWidth == 720)
            #expect(landscape.contentHeight == 540)
            #expect(landscape.portrait() == PaperSize.usLetter)
        }

        @Test("Any width and height is a paper, and margins are per side")
        func custom() {
            let paper = PaperSize(width: 300, height: 500, margins: PageMargins(top: 10, leading: 20, bottom: 30, trailing: 40))
            #expect(paper.name == "Custom")
            #expect(paper.contentWidth == 240)
            #expect(paper.contentHeight == 460)
            #expect(paper.isUsable)
        }

        @Test("Margins that consume the page leave a content area of zero, never negative, and the paper is not usable")
        func consumed() {
            let paper = PaperSize(width: 100, height: 100, margins: PageMargins(all: 80))
            #expect(paper.contentWidth == 0)
            #expect(paper.contentHeight == 0)
            #expect(!paper.isUsable)
        }

        @Test("Non-finite, zero and negative dimensions are unusable")
        func unusable() {
            #expect(!PaperSize(width: 0, height: 100).isUsable)
            #expect(!PaperSize(width: 100, height: -1).isUsable)
            #expect(!PaperSize(width: .nan, height: 100).isUsable)
            #expect(!PaperSize(width: .infinity, height: 100).isUsable)
            #expect(!PaperSize(width: 500, height: 500, margins: PageMargins(top: -1, leading: 0, bottom: 0, trailing: 0)).isUsable)
        }

        @Test("Every preset in both orientations is usable")
        func allUsable() {
            for paper in Fixtures.papers { #expect(paper.isUsable, "\(paper.name) \(paper.orientation)") }
        }
    }
}
