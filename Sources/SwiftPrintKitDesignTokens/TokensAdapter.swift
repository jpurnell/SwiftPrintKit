import DesignTokens
import SwiftPrintKit

// The kit's side of the design system. The tokens say what a printed page should look like (inks that hold their contrast on paper, a
// type scale in points per paper class, rule weights, page grids); the kit's plain values (`PrintMetrics`, `PrintPalette`) carry the
// same numbers without a dependency on DesignTokens, and this target is the only place the two meet. Nothing here draws.

extension PrintColor {
    init(_ value: ColorValue) {
        self.init(red: value.rgb.red, green: value.rgb.green, blue: value.rgb.blue)
    }
}

extension PrintTypeface {
    /// The kit's face for a theme's font family. A named family the system may not have is judged by its fallback.
    init(_ family: FontFamilyRef) {
        switch family {
        case .sans: self = .standard
        case .mono: self = .monospaced
        case .serifNewYork, .serifGaramond: self = .serif
        case .named(_, let fallback): self.init(fallback)
        }
    }
}

extension PrintPalette {
    /// The inks of a theme's print tokens, in colour or in grayscale, with every pair holding its contrast.
    ///
    /// The tokens guarantee each pair they list (text on paper 7 to 1, the rest 4.5 to 1, a rule 3 to 1). The kit also sets text over
    /// the table fill (stripes and header), which the tokens do not list, so this repairs a tone ink that is too pale there
    /// (``PrintPalette/ensuringContrast()``): an ink is darkened, never lightened, and one that already passes is left as the tokens
    /// gave it. The paper is the tokens' paper (white).
    ///
    /// ```swift
    /// import DesignTokens
    /// import SwiftPrintKit
    /// import SwiftPrintKitDesignTokens
    ///
    /// let tokens = try PrintTokens.make(for: Theme.swiss)
    /// let palette = PrintPalette(tokens: tokens, mode: .grayscale)
    /// print(palette.findings().isEmpty)   // true
    /// ```
    ///
    /// - Parameters:
    ///   - tokens: A theme's print tokens.
    ///   - mode: ``DesignTokens/PrintInkMode/colour`` or ``DesignTokens/PrintInkMode/grayscale``.
    public init(tokens: PrintTokens, mode: PrintInkMode = .colour) {
        let inks = tokens.inks(for: mode)
        self.init(
            paper: PrintColor(inks.paper), text: PrintColor(inks.text), secondaryText: PrintColor(inks.secondaryText),
            rule: PrintColor(inks.rule), fill: PrintColor(inks.fill), emphasis: PrintColor(inks.emphasis),
            positive: PrintColor(inks.positive), negative: PrintColor(inks.negative), caution: PrintColor(inks.warning),
            positiveFill: PrintColor(inks.positiveFill), negativeFill: PrintColor(inks.negativeFill),
            cautionFill: PrintColor(inks.warningFill))
        self = ensuringContrast()
    }
}

extension PrintMetrics {
    /// The numbers of a theme's print tokens for one paper: the type scale and margins of the paper's class, the rule weights, the
    /// grid and the baseline.
    ///
    /// The class comes from the paper's short edge (``PaperSize/paperClass``), the same edges DesignTokens uses, so portrait and
    /// landscape give the same metrics. A label's tracking is the theme's em tracking times the label's size, points.
    ///
    /// - Parameters:
    ///   - tokens: A theme's print tokens.
    ///   - paper: The paper the document is for.
    public init(tokens: PrintTokens, paper: PaperSize) {
        let paperClass = paper.paperClass
        let name = PaperClassName(rawValue: paperClass.rawValue) ?? .standard
        let label = tokens.type.label[name]
        let body = tokens.type.body[name]
        let grid = tokens.grids[name]
        self.init(
            typeface: PrintTypeface(body.family), labelSize: label.size, captionSize: tokens.type.caption[name].size,
            bodySize: body.size, headingSize: tokens.type.heading[name].size, titleSize: tokens.type.title[name].size,
            displaySize: tokens.type.display[name].size, bodyLeading: body.leading,
            labelTracking: max(0, label.tracking * label.size), labelUppercase: label.uppercase,
            hairline: tokens.rules.hairline[name], sectionRule: tokens.rules.section, pageRule: tokens.rules.page,
            margins: PageMargins(
                top: grid.margins.top, leading: grid.margins.leading, bottom: grid.margins.bottom, trailing: grid.margins.trailing),
            gutter: grid.gutter, columns: grid.columns, baseline: grid.baseline, paperClass: paperClass)
    }
}

extension PaperSize {
    /// This paper with the page margins the tokens give its class (36 pt on pocket sheets, 54 on office paper, 72 on posters in the
    /// Swiss tokens), so the content area is the one the grid was laid out for.
    ///
    /// - Parameter tokens: A theme's print tokens.
    public func applyingMargins(of tokens: PrintTokens) -> PaperSize {
        PrintMetrics(tokens: tokens, paper: self).apply(to: self)
    }
}

#if canImport(SwiftUI)
import SwiftPrintKitRenderer

extension PrintStyle {
    /// A style from a theme's print tokens, for one paper and one ink mode: the Swiss print look, so a printed page shares the screen's.
    ///
    /// The type is the tokens' scale for the paper's class, the inks are the tokens' paper-safe inks (every pair holding its contrast,
    /// in colour or in grayscale), a section heading carries the tokens' section rule above it, and keys, table headers and card
    /// labels use the label role. The paper's margins are not part of a style: set them with
    /// ``PaperSize/applyingMargins(of:)`` so the content area is the one the grid was laid out for.
    ///
    /// ```swift
    /// import DesignTokens
    /// import SwiftPrintKit
    /// import SwiftPrintKitDesignTokens
    /// import SwiftPrintKitRenderer
    ///
    /// @MainActor func render(_ document: PrintDocument) throws -> Data {
    ///     let tokens = try PrintTokens.make(for: Theme.swiss)
    ///     let paper = PaperSize.a4.applyingMargins(of: tokens)
    ///     let style = try PrintStyle(tokens: tokens, paper: paper)
    ///     return try PDFExporter(style: style).export(document, paper: paper).data
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - tokens: A theme's print tokens.
    ///   - paper: The paper the document is for; its class picks the sizes.
    ///   - mode: ``DesignTokens/PrintInkMode/colour`` or ``DesignTokens/PrintInkMode/grayscale``.
    /// - Throws: ``PrintError/invalidOptions(_:)`` when the tokens ask for a size the kit cannot print (a type below the 8 pt floor, or
    ///   a non-finite number). Tokens made by `PrintTokens.make` never do.
    public init(tokens: PrintTokens, paper: PaperSize, mode: PrintInkMode = .colour) throws {
        let metrics = PrintMetrics(tokens: tokens, paper: paper)
        guard metrics.isUsable else {
            throw PrintError.invalidOptions("the print tokens for a \(metrics.paperClass.rawValue) paper ask for a size the kit cannot print")
        }
        self.init(metrics: metrics, palette: PrintPalette(tokens: tokens, mode: mode))
    }
}
#endif
