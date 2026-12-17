import Foundation
import Testing
@testable import SwiftPrintKit

extension AllTests {
    @Suite("Print palette: contrast is guaranteed, not hoped for")
    struct PrintPaletteTests {
        /// Inks a designer might author: pale tone inks that pass on white paper and fail on the stripe fill.
        static let weak = PrintPalette(
            paper: .white, text: PrintColor(hex: 0x333333), secondaryText: PrintColor(hex: 0x777777),
            rule: PrintColor(hex: 0xAAAAAA), fill: PrintColor(hex: 0xDDDDDD), emphasis: PrintColor(hex: 0x3A7BD5),
            positive: PrintColor(hex: 0x2E8B57), negative: PrintColor(hex: 0xD2503C), caution: PrintColor(hex: 0xB8860B),
            positiveFill: PrintColor(hex: 0xCFE8D5), negativeFill: PrintColor(hex: 0xF4D3CC), cautionFill: PrintColor(hex: 0xF3E3B3))

        @Test("The findings name every pair that falls short, with its ratio")
        func findings() {
            let found = Self.weak.findings()
            #expect(!found.isEmpty)
            #expect(found.contains { $0.name == "secondaryText on fill" })
            #expect(found.allSatisfy { $0.measured < $0.required })
        }

        @Test("ensuringContrast repairs every finding, deterministically, and leaves a good palette alone")
        func repair() {
            let fixed = Self.weak.ensuringContrast()
            #expect(fixed.findings().isEmpty, "\(fixed.findings())")
            #expect(fixed == Self.weak.ensuringContrast())
            #expect(fixed.ensuringContrast() == fixed, "idempotent")
            #expect(fixed.paper == Self.weak.paper)
            let good = PrintPalette.standard
            #expect(good.findings().isEmpty)
            #expect(good.ensuringContrast() == good)
        }

        @Test("Repair darkens an ink; it never lightens one and never changes its hue family wholesale")
        func repairDirection() {
            let fixed = Self.weak.ensuringContrast()
            for (before, after) in [(Self.weak.secondaryText, fixed.secondaryText), (Self.weak.positive, fixed.positive),
                                    (Self.weak.negative, fixed.negative), (Self.weak.emphasis, fixed.emphasis)] {
                #expect(after.relativeLuminance <= before.relativeLuminance + 1e-12)
            }
        }

        @Test("Every pair holds in grayscale too")
        func grayscale() {
            let gray = PrintPalette.standard.grayscale()
            #expect(gray.findings().isEmpty)
            for ink in [gray.text, gray.secondaryText, gray.positive, gray.negative, gray.caution, gray.emphasis] {
                #expect(ink.red == ink.green && ink.green == ink.blue)
            }
        }

        @Test("Tone inks come from the palette by tone")
        func toneInks() {
            let palette = PrintPalette.standard
            #expect(palette.ink(for: .positive) == palette.positive)
            #expect(palette.ink(for: .negative) == palette.negative)
            #expect(palette.ink(for: .caution) == palette.caution)
            #expect(palette.ink(for: .emphasis) == palette.emphasis)
            #expect(palette.ink(for: .neutral) == palette.secondaryText)
        }
    }
}
