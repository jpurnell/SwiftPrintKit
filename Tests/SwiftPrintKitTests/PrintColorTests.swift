import Foundation
import SwiftDeterminism
import Testing
@testable import SwiftPrintKit

extension AllTests {
    @Suite("PrintColor: the readable-on-paper rule")
    struct PrintColorTests {
        /// Contrast worked by hand: black on white is (1 + 0.05) / (0 + 0.05) = 21.
        @Test("Black on white is 21 to 1, white on white is 1 to 1, and the ratio is symmetric")
        func knownRatios() {
            #expect(abs(PrintColor.black.contrastRatio(with: .white) - 21) < 1e-9)
            #expect(abs(PrintColor.white.contrastRatio(with: .black) - 21) < 1e-9)
            #expect(abs(PrintColor.white.contrastRatio(with: .white) - 1) < 1e-12)
            let grey = PrintColor(hex: 0x767676)
            #expect(abs(grey.contrastRatio(with: .white) - PrintColor.white.contrastRatio(with: grey)) < 1e-12)
            // #767676 is the lightest grey that passes 4.5:1 on white (WCAG's own worked example, 4.54).
            #expect(grey.contrastRatio(with: .white) > 4.5)
            #expect(PrintColor(hex: 0x777777).contrastRatio(with: .white) > 4.4)
            #expect(PrintColor(hex: 0x777777).contrastRatio(with: .white) < 4.5)
        }

        @Test("Relative luminance: 0 for black, 1 for white, and the channels weigh 0.2126, 0.7152, 0.0722")
        func luminance() {
            #expect(PrintColor.black.relativeLuminance == 0)
            #expect(abs(PrintColor.white.relativeLuminance - 1) < 1e-12)
            #expect(abs(PrintColor(hex: 0xFF0000).relativeLuminance - 0.2126) < 1e-9)
            #expect(abs(PrintColor(hex: 0x00FF00).relativeLuminance - 0.7152) < 1e-9)
            #expect(abs(PrintColor(hex: 0x0000FF).relativeLuminance - 0.0722) < 1e-9)
        }

        @Test("The two ends WineTaster's heat map prints on: pale blue takes black, viridian takes white")
        func heatMapEnds() {
            #expect(PrintColor.readableText(on: PrintColor(hex: 0xB3DBFF)) == .black)
            #expect(PrintColor.readableText(on: PrintColor(hex: 0x007F68)) == .white)
        }

        @Test("Every colour on a 5-step grid of the RGB cube gets text that passes 4.5 to 1")
        func gridPasses() {
            var worst = Double.infinity
            for red in stride(from: 0, through: 255, by: 5) {
                for green in stride(from: 0, through: 255, by: 5) {
                    for blue in stride(from: 0, through: 255, by: 5) {
                        let background = PrintColor(red: UInt8(red), green: UInt8(green), blue: UInt8(blue))
                        let text = PrintColor.readableText(on: background)
                        let ratio = text.contrastRatio(with: background)
                        worst = min(worst, ratio)
                        #expect(ratio >= PrintColor.minimumTextContrast, "\(background) -> \(text) at \(ratio)")
                    }
                }
            }
            // The worst case is a mid grey, where black and white tie at about 4.58 (not 4.5 exactly): the rule has headroom.
            #expect(worst > 4.57)
        }

        @Test("20,000 seeded random colours all pass, and the same seed draws the same colours")
        func randomPasses() {
            var rng = SplitMix64(seed: 0x9217_2026)
            var first: [PrintColor] = []
            for _ in 0..<20_000 {
                let background = PrintColor(
                    red: UInt8.random(in: 0...255, using: &rng), green: UInt8.random(in: 0...255, using: &rng),
                    blue: UInt8.random(in: 0...255, using: &rng))
                first.append(background)
                #expect(PrintColor.readableText(on: background).contrastRatio(with: background) >= 4.5, "\(background)")
            }
            var again = SplitMix64(seed: 0x9217_2026)
            #expect(UInt8.random(in: 0...255, using: &again) == first[0].red)
        }

        @Test("A gradient from pale blue to viridian passes at every one of 1,001 steps")
        func gradientPasses() {
            let low = PrintColor(hex: 0xB3DBFF)
            let high = PrintColor(hex: 0x007F68)
            for step in 0...1000 {
                let fill = low.mixed(with: high, amount: Double(step) / 1000)
                #expect(PrintColor.readableText(on: fill).contrastRatio(with: fill) >= 4.5, "step \(step)")
            }
            #expect(low.mixed(with: high, amount: 0) == low)
            #expect(low.mixed(with: high, amount: 1) == high)
            #expect(low.mixed(with: high, amount: -3) == low)
            #expect(low.mixed(with: high, amount: .nan) == low)
        }

        @Test("A preferred ink is kept when it passes and replaced by black or white when it does not")
        func preferredInk() {
            let navy = PrintColor(hex: 0x1F3A68)
            #expect(PrintColor.readableText(preferring: navy, on: .white) == navy)
            #expect(PrintColor.readableText(preferring: navy, on: PrintColor(hex: 0x203060)) == .white)
            let pale = PrintColor(hex: 0xCCCCCC)
            #expect(PrintColor.readableText(preferring: pale, on: .white) == .black)
            for step in 0...255 {
                let background = PrintColor(red: UInt8(step), green: UInt8(255 - step), blue: UInt8(step / 2))
                let chosen = PrintColor.readableText(preferring: pale, on: background)
                #expect(chosen.contrastRatio(with: background) >= 4.5)
            }
        }

        @Test("Hex and channels round trip, and the value is Codable")
        func construction() throws {
            let colour = PrintColor(hex: 0x12AB9F)
            #expect(colour.red == 0x12 && colour.green == 0xAB && colour.blue == 0x9F)
            let data = try JSONEncoder().encode(colour)
            #expect(try JSONDecoder().decode(PrintColor.self, from: data) == colour)
        }
    }

    @Suite("Model additions the renderer needs")
    struct ModelAdditionTests {
        @Test("A document has a subtitle, empty by default; a callout has a severity, a note by default")
        func defaults() {
            #expect(PrintDocument(title: "T", sections: []).subtitle.isEmpty)
            #expect(PrintDocument(title: "T", subtitle: "Scanned today", sections: []).subtitle == "Scanned today")
            #expect(PrintCallout(id: "c", text: "x").severity == .note)
            #expect(PrintCallout(id: "c", text: "x", severity: .problem).severity == .problem)
        }

        @Test("Every severity has a distinct word, so status never rests on colour")
        func severityWords() {
            let words = PrintSeverity.allCases.map(\.label)
            #expect(Set(words).count == PrintSeverity.allCases.count)
            #expect(words.allSatisfy { !$0.isEmpty })
        }

        @Test("renderFailed is a typed error with a description that carries its reason")
        func renderFailed() {
            let error = PrintError.renderFailed("no context")
            #expect(error.description.contains("no context"))
            #expect(error == PrintError.renderFailed("no context"))
            #expect(error != PrintError.renderFailed("other"))
        }
    }
}
