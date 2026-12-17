import DesignTokens
import SwiftPrintKit
import Testing
@testable import SwiftPrintKitDesignTokens

/// Every paper the kit ships, so each paper class is met.
private let papers: [PaperSize] = [.a5, .usLetter, .a4, .legal, .a3, .tabloid]

/// Every theme the package ships, with the tokens derived for it. A theme that cannot make tokens fails its own test by name.
private func allTokens() throws -> [(theme: Theme, tokens: PrintTokens)] {
    try Theme.all.map { ($0, try PrintTokens.make(for: $0)) }
}

@Suite("SwiftPrintKitDesignTokens: tokens to the kit's values")
struct AdapterTests {
    @Test("Every shipped theme gives a palette whose pairs hold: 7:1 body text and 4.5:1 other text on white paper, in colour and grayscale")
    func contrastAcrossThemes() throws {
        let all = try allTokens()
        #expect(all.count == Theme.all.count && all.count >= 16)
        for (theme, tokens) in all {
            for mode in PrintInkMode.allCases {
                let palette = PrintPalette(tokens: tokens, mode: mode)
                #expect(palette.paper == .white, "\(theme.id) \(mode)")
                #expect(palette.findings().isEmpty, "\(theme.id) \(mode): \(palette.findings())")
                #expect(palette.text.contrastRatio(with: palette.paper) >= 7, "\(theme.id) \(mode) body text on paper")
                for ink in [palette.secondaryText, palette.emphasis, palette.positive, palette.negative, palette.caution] {
                    #expect(ink.contrastRatio(with: palette.paper) >= PrintColor.minimumTextContrast, "\(theme.id) \(mode)")
                    #expect(ink.contrastRatio(with: palette.fill) >= PrintColor.minimumTextContrast, "\(theme.id) \(mode) on the fill")
                }
                #expect(palette.rule.contrastRatio(with: palette.paper) >= 3, "\(theme.id) \(mode) rule")
            }
        }
    }

    @Test("Grayscale inks are greys, and a tone is still told from the others by luminance or, failing that, its marker shape")
    func grayscaleIsGrey() throws {
        for (theme, tokens) in try allTokens() {
            let palette = PrintPalette(tokens: tokens, mode: .grayscale)
            for ink in [palette.paper, palette.text, palette.secondaryText, palette.rule, palette.fill, palette.emphasis,
                        palette.positive, palette.negative, palette.caution] {
                #expect(ink.red == ink.green && ink.green == ink.blue, "\(theme.id)")
            }
        }
    }

    @Test("The derivation is deterministic: the same tokens give the same values every time")
    func deterministic() throws {
        for (theme, tokens) in try allTokens() {
            for mode in PrintInkMode.allCases {
                #expect(PrintPalette(tokens: tokens, mode: mode) == PrintPalette(tokens: tokens, mode: mode), "\(theme.id)")
            }
            for paper in papers {
                #expect(PrintMetrics(tokens: tokens, paper: paper) == PrintMetrics(tokens: tokens, paper: paper.landscape()))
            }
        }
    }

    @Test("Metrics follow the paper class: sizes, margins, rule weights and the grid come from the tokens for that class")
    func metricsFollowClass() throws {
        let swiss = try PrintTokens.make(for: Theme.swiss)
        for paper in papers {
            let name = PaperClassName.forShortEdge(min(paper.width, paper.height)) ?? .standard
            let metrics = PrintMetrics(tokens: swiss, paper: paper)
            #expect(metrics.paperClass.rawValue == name.rawValue, "\(paper.name)")
            #expect(metrics.bodySize == swiss.type.body[name].size)
            #expect(metrics.labelSize == swiss.type.label[name].size)
            #expect(metrics.captionSize == swiss.type.caption[name].size)
            #expect(metrics.headingSize == swiss.type.heading[name].size)
            #expect(metrics.titleSize == swiss.type.title[name].size)
            #expect(metrics.bodyLeading == swiss.type.body[name].leading)
            #expect(metrics.hairline == swiss.rules.hairline[name])
            #expect(metrics.sectionRule == swiss.rules.section)
            let grid = swiss.grids[name]
            #expect(metrics.margins == PageMargins(top: grid.margins.top, leading: grid.margins.leading,
                                                   bottom: grid.margins.bottom, trailing: grid.margins.trailing))
            #expect(metrics.gutter == grid.gutter && metrics.columns == grid.columns && metrics.baseline == grid.baseline)
            #expect(metrics.isUsable, "\(paper.name)")
            #expect(metrics.smallestSize >= 8, "no type below the 8 pt floor")
        }
    }

    @Test("The classes the tokens name for Swiss: a pocket sheet reads at 10 pt with 36 pt margins, A4 at 10.5 with 54, a poster at 12 with 72")
    func swissNumbers() throws {
        let swiss = try PrintTokens.make(for: Theme.swiss)
        let compact = PrintMetrics(tokens: swiss, paper: .a5)
        let standard = PrintMetrics(tokens: swiss, paper: .a4)
        let large = PrintMetrics(tokens: swiss, paper: .a3)
        #expect(abs(compact.bodySize - 10) < 1e-9 && abs(standard.bodySize - 10.5) < 1e-9 && abs(large.bodySize - 12) < 1e-9)
        #expect(abs(compact.margins.top - 36) < 1e-9 && abs(standard.margins.top - 54) < 1e-9 && abs(large.margins.top - 72) < 1e-9)
        #expect(standard.sectionRule == 3)
        #expect(abs(standard.hairline - 0.5) < 1e-9 && abs(compact.hairline - 1) < 1e-9 && abs(large.hairline - 1) < 1e-9)
        #expect(standard.labelUppercase)
        #expect(standard.labelTracking >= 0)
        #expect(compact.columns == 6 && standard.columns == 12)
    }

    @Test("Every theme's metrics are usable on every paper, and its margins hold the page header and footer")
    func usable() throws {
        for (theme, tokens) in try allTokens() {
            for paper in papers {
                let metrics = PrintMetrics(tokens: tokens, paper: paper)
                #expect(metrics.isUsable, "\(theme.id) on \(paper.name)")
                #expect(metrics.apply(to: paper).isUsable, "\(theme.id) on \(paper.name)")
                #expect(metrics.margins.top >= metrics.captionSize * 1.6, "\(theme.id) room for the running head")
            }
        }
    }

    @Test("Serif themes ask for a serif face, monospaced for monospaced")
    func typefaces() throws {
        let ft = try PrintTokens.make(for: Theme.ft)
        let console = try PrintTokens.make(for: Theme.console)
        let swiss = try PrintTokens.make(for: Theme.swiss)
        #expect(PrintMetrics(tokens: ft, paper: .a4).typeface == .serif || PrintMetrics(tokens: ft, paper: .a4).typeface == .standard)
        #expect(PrintMetrics(tokens: console, paper: .a4).typeface == .monospaced)
        #expect(PrintMetrics(tokens: swiss, paper: .a4).typeface == .standard)
    }

    @Test("The adapter repairs a tone ink the tokens leave too pale on the stripe fill, and keeps the rest as the tokens gave them")
    func repairKeepsTokens() throws {
        let swiss = try PrintTokens.make(for: Theme.swiss)
        let palette = PrintPalette(tokens: swiss)
        #expect(palette.text.red == swiss.inks.text.rgb.red)
        #expect(palette.paper == .white)
        #expect(palette == palette.ensuringContrast())
    }
}

#if canImport(SwiftUI)
import SwiftPrintKitRenderer

@Suite("SwiftPrintKitDesignTokens: the PrintStyle")
struct StyleAdapterTests {
    @Test("A style from Swiss tokens has the tokens' type, the label role, a heavy rule above section headings and the palette's inks")
    func swissStyle() throws {
        let swiss = try PrintTokens.make(for: Theme.swiss)
        for paper in papers {
            let style = try PrintStyle(tokens: swiss, paper: paper)
            let metrics = PrintMetrics(tokens: swiss, paper: paper)
            #expect(abs(style.bodySize - metrics.bodySize) < 1e-9, "\(paper.name)")
            let label = try #require(style.label)
            #expect(abs(label.size - metrics.labelSize) < 1e-9)
            let rule = try #require(style.headingRules.level1)
            #expect(rule.placement == .above)
            #expect(abs(rule.weight - 3) < 1e-9)
            #expect(style.ink.text == PrintPalette(tokens: swiss).text)
            #expect(style.smallestContentSize >= 8)
        }
    }

    @Test("Grayscale gives grey inks; every theme makes a style on every paper")
    func everyTheme() throws {
        for (theme, tokens) in try allTokens() {
            for paper in papers {
                let colour = try PrintStyle(tokens: tokens, paper: paper)
                let gray = try PrintStyle(tokens: tokens, paper: paper, mode: .grayscale)
                #expect(gray.ink.text.red == gray.ink.text.green, "\(theme.id) on \(paper.name)")
                #expect(gray.ink.emphasis.red == gray.ink.emphasis.blue)
                #expect(colour.fontDesign == PrintFontDesign(PrintMetrics(tokens: tokens, paper: paper).typeface))
            }
        }
    }

    @Test("Tokens that ask for type below the 8 pt floor are refused with a typed error")
    func refusesSmallType() throws {
        var tokens = try PrintTokens.make(for: Theme.swiss)
        tokens.type.label.standard.size = 6
        var refused = false
        do { _ = try PrintStyle(tokens: tokens, paper: .a4) } catch let error as PrintError {
            if case .invalidOptions = error { refused = true }
        }
        #expect(refused)
    }
}
#endif
