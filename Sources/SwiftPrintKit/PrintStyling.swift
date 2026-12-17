import Foundation

/// A coarse size of paper, by its short edge, so a layout can ask for more columns on a poster than on a pocket card.
///
/// The class does not depend on orientation: A4 held sideways is still ``standard``. The edges are the ones DesignTokens'
/// print tokens use (504 pt and 720 pt, 7 in and 10 in), so the adapter and the kit agree on which class a sheet is in.
public enum PaperClass: String, Sendable, Hashable, Codable, CaseIterable {
    /// A short edge under 504 pt (7 in): A5 and smaller.
    case compact
    /// A short edge from 504 pt up to 720 pt (10 in): Letter, A4, Legal.
    case standard
    /// A short edge of 720 pt or more: A3, Tabloid and up.
    case large

    /// The short edge at which ``standard`` begins, in points.
    public static let standardFrom = 504.0
    /// The short edge at which ``large`` begins, in points.
    public static let largeFrom = 720.0

    /// The class of a short edge in points. A non-finite or non-positive edge is ``standard``.
    public init(shortEdge: Double) {
        guard shortEdge.isFinite, shortEdge > 0 else {
            self = .standard
            return
        }
        if shortEdge < Self.standardFrom {
            self = .compact
        } else if shortEdge < Self.largeFrom {
            self = .standard
        } else {
            self = .large
        }
    }
}

extension PaperSize {
    /// The paper's class, by its short edge (see ``PaperClass``). The same for portrait and landscape.
    public var paperClass: PaperClass { PaperClass(shortEdge: min(width, height)) }
}

/// The typeface family a style asks for. The renderer maps each to a system design; an app that wants a particular font sets it itself.
public enum PrintTypeface: String, Sendable, Hashable, Codable, CaseIterable {
    /// The system sans-serif.
    case standard
    /// A serif face.
    case serif
    /// A rounded face.
    case rounded
    /// A monospaced face.
    case monospaced
}

/// The numbers a printed page is built from, as a plain value: sizes in points, rule weights, margins, the grid. Foundation only.
///
/// This is the core-side half of a print style. The renderer's `PrintStyle` is SwiftUI and cannot be built on Linux, so everything
/// arithmetic (what an adapter derives from design tokens: sizes per paper class, rule weights, margins, spacing) lives here, where
/// it is tested everywhere, and the renderer maps it onto `PrintStyle`. An app that does not use design tokens may fill it in by hand.
///
/// Every size is in points and none may be below the 8 pt floor the paginator keeps (``PaginationOptions/minimumTypeSize``): an
/// adapter must not author a smaller one.
public struct PrintMetrics: Sendable, Hashable {
    /// The typeface family.
    public var typeface: PrintTypeface
    /// The label role's size: small tracked capitals that name things.
    public var labelSize: Double
    /// The caption size (page header and footer, card footers).
    public var captionSize: Double
    /// The body size.
    public var bodySize: Double
    /// The size of a section heading (level 1 uses it; deeper levels step down).
    public var headingSize: Double
    /// The size of a masthead's title.
    public var titleSize: Double
    /// The size of the display register (one large statement per page).
    public var displaySize: Double
    /// The body's line pitch, in points: the baseline grid unit.
    public var bodyLeading: Double
    /// Extra space between the letters of a label, in points.
    public var labelTracking: Double
    /// Whether a label is set in capitals.
    public var labelUppercase: Bool
    /// The weight of a hairline rule, in points.
    public var hairline: Double
    /// The weight of a section rule, in points (the heavy rule across the top of a section, a card or a masthead).
    public var sectionRule: Double
    /// The weight of a page rule, in points.
    public var pageRule: Double
    /// The page margins for this class of paper.
    public var margins: PageMargins
    /// The gutter between columns of the page grid, in points.
    public var gutter: Double
    /// The number of columns of the page grid.
    public var columns: Int
    /// The baseline grid unit, in points.
    public var baseline: Double
    /// The paper class these numbers are for.
    public var paperClass: PaperClass

    /// Creates a set of metrics. Every default is the standard-paper house value.
    public init(
        typeface: PrintTypeface = .standard, labelSize: Double = 8, captionSize: Double = 8.5, bodySize: Double = 10.5,
        headingSize: Double = 13, titleSize: Double = 22, displaySize: Double = 36, bodyLeading: Double = 14,
        labelTracking: Double = 0.6, labelUppercase: Bool = true, hairline: Double = 0.5, sectionRule: Double = 3,
        pageRule: Double = 8, margins: PageMargins = PageMargins(all: 54), gutter: Double = 16, columns: Int = 12,
        baseline: Double = 14, paperClass: PaperClass = .standard
    ) {
        self.typeface = typeface
        self.labelSize = labelSize
        self.captionSize = captionSize
        self.bodySize = bodySize
        self.headingSize = headingSize
        self.titleSize = titleSize
        self.displaySize = displaySize
        self.bodyLeading = bodyLeading
        self.labelTracking = labelTracking
        self.labelUppercase = labelUppercase
        self.hairline = hairline
        self.sectionRule = sectionRule
        self.pageRule = pageRule
        self.margins = margins
        self.gutter = gutter
        self.columns = columns
        self.baseline = baseline
        self.paperClass = paperClass
    }

    /// The smallest type size these metrics ask for, in points.
    public var smallestSize: Double { min(labelSize, captionSize, bodySize) }

    /// Whether every number is finite and sensible and no type is below the 8 pt floor.
    public var isUsable: Bool {
        let sizes = [labelSize, captionSize, bodySize, headingSize, titleSize, displaySize]
        guard sizes.allSatisfy({ $0.isFinite && $0 >= PaginationOptions().minimumTypeSize }) else { return false }
        let positives = [bodyLeading, hairline, sectionRule, pageRule, gutter, baseline]
        guard positives.allSatisfy({ $0.isFinite && $0 > 0 }), labelTracking.isFinite, labelTracking >= 0 else { return false }
        return columns >= 1
    }

    /// The paper with these metrics' margins.
    public func apply(to paper: PaperSize) -> PaperSize { paper.with(margins: margins) }
}

/// One contrast requirement a ``PrintPalette`` missed.
public struct PrintPaletteFinding: Sendable, Hashable {
    /// The pair, by name: "secondaryText on fill".
    public var name: String
    /// The ratio the pair has.
    public var measured: Double
    /// The ratio it needed.
    public var required: Double
}

/// The inks of a printed page, as plain colours, and the contrast the pairs among them must hold.
///
/// The requirements are DesignTokens' print pairs: body text on paper 7 to 1, every other text 4.5 to 1 (on paper, on the fill,
/// and a status ink on its own tinted fill), a rule on paper 3 to 1. ``findings()`` lists what falls short; ``ensuringContrast()``
/// darkens each failing ink, by the least step that passes, so a palette authored a little pale still prints readably.
/// ``PrintColor`` remains the last guard at draw time for any colour a caller passes later.
public struct PrintPalette: Sendable, Hashable {
    /// The page.
    public var paper: PrintColor
    /// Body text.
    public var text: PrintColor
    /// Secondary text: labels, captions, descriptions.
    public var secondaryText: PrintColor
    /// Rules and borders.
    public var rule: PrintColor
    /// Behind a table header and stripes.
    public var fill: PrintColor
    /// The accent, for the one thing that matters.
    public var emphasis: PrintColor
    /// A favourable status.
    public var positive: PrintColor
    /// An unfavourable status.
    public var negative: PrintColor
    /// A caution.
    public var caution: PrintColor
    /// The pale tint behind a favourable status.
    public var positiveFill: PrintColor
    /// The pale tint behind an unfavourable status.
    public var negativeFill: PrintColor
    /// The pale tint behind a caution.
    public var cautionFill: PrintColor

    /// Creates a palette.
    public init(
        paper: PrintColor, text: PrintColor, secondaryText: PrintColor, rule: PrintColor, fill: PrintColor, emphasis: PrintColor,
        positive: PrintColor, negative: PrintColor, caution: PrintColor, positiveFill: PrintColor, negativeFill: PrintColor,
        cautionFill: PrintColor
    ) {
        self.paper = paper
        self.text = text
        self.secondaryText = secondaryText
        self.rule = rule
        self.fill = fill
        self.emphasis = emphasis
        self.positive = positive
        self.negative = negative
        self.caution = caution
        self.positiveFill = positiveFill
        self.negativeFill = negativeFill
        self.cautionFill = cautionFill
    }

    /// Neutral greys with a blue, green, red and amber that read on white and survive a black-and-white printer.
    public static let standard = PrintPalette(
        paper: .white, text: PrintColor(hex: 0x1C1C1E), secondaryText: PrintColor(hex: 0x4A4A4F), rule: PrintColor(hex: 0x8E8E93),
        fill: PrintColor(hex: 0xE5E5EA), emphasis: PrintColor(hex: 0x0A4A8A), positive: PrintColor(hex: 0x1B6E3A),
        negative: PrintColor(hex: 0xA3201A), caution: PrintColor(hex: 0x7A5200), positiveFill: PrintColor(hex: 0xDFF1E4),
        negativeFill: PrintColor(hex: 0xFBE3E0), cautionFill: PrintColor(hex: 0xFFF3CC))

    /// The ink a tone is drawn in. ``PrintTone/neutral`` is the secondary text ink.
    public func ink(for tone: PrintTone) -> PrintColor {
        switch tone {
        case .neutral: secondaryText
        case .emphasis: emphasis
        case .positive: positive
        case .negative: negative
        case .caution: caution
        }
    }

    /// The least contrast of body text on the paper, 7 to 1.
    static let bodyContrast = 7.0
    /// The least contrast of any other text, 4.5 to 1.
    static let textContrast = PrintColor.minimumTextContrast
    /// The least contrast of a rule on the paper, 3 to 1.
    static let ruleContrast = 3.0

    /// Every pair the palette promises, as (name, foreground, background, required ratio).
    func pairs() -> [(name: String, foreground: PrintColor, background: PrintColor, required: Double)] {
        var result: [(String, PrintColor, PrintColor, Double)] = [
            ("text on paper", text, paper, Self.bodyContrast),
            ("secondaryText on paper", secondaryText, paper, Self.textContrast),
            ("text on fill", text, fill, Self.textContrast),
            ("secondaryText on fill", secondaryText, fill, Self.textContrast),
            ("emphasis on paper", emphasis, paper, Self.textContrast),
            ("emphasis on fill", emphasis, fill, Self.textContrast),
            ("rule on paper", rule, paper, Self.ruleContrast),
        ]
        for (name, ink, tint) in [("positive", positive, positiveFill), ("negative", negative, negativeFill),
                                  ("caution", caution, cautionFill)] {
            result.append(("\(name) on paper", ink, paper, Self.textContrast))
            result.append(("\(name) on fill", ink, fill, Self.textContrast))
            result.append(("\(name) on \(name)Fill", ink, tint, Self.textContrast))
        }
        return result
    }

    /// The pairs that fall short of their required contrast. Empty means the palette is readable.
    public func findings() -> [PrintPaletteFinding] {
        pairs().compactMap { pair in
            let measured = pair.foreground.contrastRatio(with: pair.background)
            guard measured < pair.required else { return nil }
            return PrintPaletteFinding(name: pair.name, measured: measured, required: pair.required)
        }
    }

    /// This palette with each failing ink darkened, by the smallest 2 percent step toward black that satisfies every pair the ink is in.
    ///
    /// Only inks move (never the paper, never a fill), a palette with no findings is returned unchanged, and the result is
    /// deterministic and idempotent.
    public func ensuringContrast() -> PrintPalette {
        var result = self
        func darkened(_ ink: PrintColor, against constraints: [(PrintColor, Double)]) -> PrintColor {
            func holds(_ candidate: PrintColor) -> Bool {
                constraints.allSatisfy { candidate.contrastRatio(with: $0.0) >= $0.1 }
            }
            guard !holds(ink) else { return ink }
            for step in 1...50 {
                let candidate = ink.mixed(with: .black, amount: Double(step) / 50)
                if holds(candidate) { return candidate }
            }
            return .black
        }
        result.text = darkened(text, against: [(paper, Self.bodyContrast), (fill, Self.textContrast)])
        result.secondaryText = darkened(secondaryText, against: [(paper, Self.textContrast), (fill, Self.textContrast)])
        result.emphasis = darkened(emphasis, against: [(paper, Self.textContrast), (fill, Self.textContrast)])
        result.rule = darkened(rule, against: [(paper, Self.ruleContrast)])
        result.positive = darkened(
            positive, against: [(paper, Self.textContrast), (fill, Self.textContrast), (positiveFill, Self.textContrast)])
        result.negative = darkened(
            negative, against: [(paper, Self.textContrast), (fill, Self.textContrast), (negativeFill, Self.textContrast)])
        result.caution = darkened(
            caution, against: [(paper, Self.textContrast), (fill, Self.textContrast), (cautionFill, Self.textContrast)])
        return result
    }

    /// The palette as a grayscale printer shows it: every colour replaced by the grey of the same relative luminance, so every
    /// contrast ratio is preserved (to within 8-bit rounding, which ``ensuringContrast()`` absorbs).
    public func grayscale() -> PrintPalette {
        PrintPalette(
            paper: paper.grayscale(), text: text.grayscale(), secondaryText: secondaryText.grayscale(), rule: rule.grayscale(),
            fill: fill.grayscale(), emphasis: emphasis.grayscale(), positive: positive.grayscale(), negative: negative.grayscale(),
            caution: caution.grayscale(), positiveFill: positiveFill.grayscale(), negativeFill: negativeFill.grayscale(),
            cautionFill: cautionFill.grayscale()).ensuringContrast()
    }
}

extension PrintColor {
    /// The grey of the same WCAG relative luminance: the colour a grayscale printer would show.
    public func grayscale() -> PrintColor {
        let luminance = min(max(relativeLuminance, 0), 1)
        let encoded = luminance <= 0.0031308 ? 12.92 * luminance : 1.055 * pow(luminance, 1 / 2.4) - 0.055
        guard let channel = UInt8(exactly: min(max((encoded * 255).rounded(), 0), 255)) else { return .black }
        return PrintColor(red: channel, green: channel, blue: channel)
    }
}
