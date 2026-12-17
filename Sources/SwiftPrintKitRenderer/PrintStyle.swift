#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

/// The typeface family a printed page uses. The renderer always uses explicit point sizes, never Dynamic Type, so a page
/// measures and prints the same on every device.
public enum PrintFontDesign: Sendable, Hashable, CaseIterable {
    /// The system sans-serif.
    case standard
    /// A serif face.
    case serif
    /// A rounded face.
    case rounded
    /// A monospaced face.
    case monospaced

    /// The design a core `PrintTypeface` asks for.
    public init(_ typeface: PrintTypeface) {
        switch typeface {
        case .standard: self = .standard
        case .serif: self = .serif
        case .rounded: self = .rounded
        case .monospaced: self = .monospaced
        }
    }

    var design: Font.Design {
        switch self {
        case .standard: .default
        case .serif: .serif
        case .rounded: .rounded
        case .monospaced: .monospaced
        }
    }
}

/// The inks a printed page uses, as plain colour values. A page is always drawn in the light appearance, on white.
///
/// Every text colour that sits on a fill is chosen with `PrintColor.readableText(preferring:on:)`, so the
/// text passes 4.5 to 1 whatever inks you pass here. The defaults are neutral greys and a pale amber and red that survive a
/// black-and-white printer; status never rests on those colours (a callout always prints its word).
public struct PrintInk: Sendable, Hashable {
    /// The page itself.
    public var paper: PrintColor
    /// Body text. Used where it reads on the fill behind it, otherwise black or white.
    public var text: PrintColor
    /// Secondary text (the page header and footer).
    public var secondaryText: PrintColor
    /// Rules and borders.
    public var rule: PrintColor
    /// Behind a table's header row.
    public var headerFill: PrintColor
    /// Behind every other table row, so a long row reads across.
    public var stripeFill: PrintColor
    /// Behind a note callout.
    public var noteFill: PrintColor
    /// Behind a warning callout.
    public var warningFill: PrintColor
    /// Behind a problem callout.
    public var problemFill: PrintColor
    /// The accent: a chip's outline for `PrintTone/emphasis`.
    public var emphasis: PrintColor
    /// A favourable status: a chip's outline and marker for `PrintTone/positive`.
    public var positive: PrintColor
    /// An unfavourable status: `PrintTone/negative`.
    public var negative: PrintColor
    /// A caution: `PrintTone/caution`.
    public var caution: PrintColor

    /// Creates a set of inks. Every default is a neutral that prints legibly in greyscale.
    public init(
        paper: PrintColor = .white,
        text: PrintColor = PrintColor(hex: 0x1C1C1E),
        secondaryText: PrintColor = PrintColor(hex: 0x4A4A4F),
        rule: PrintColor = PrintColor(hex: 0x8E8E93),
        headerFill: PrintColor = PrintColor(hex: 0xE5E5EA),
        stripeFill: PrintColor = PrintColor(hex: 0xF4F4F6),
        noteFill: PrintColor = PrintColor(hex: 0xF2F2F7),
        warningFill: PrintColor = PrintColor(hex: 0xFFF3CC),
        problemFill: PrintColor = PrintColor(hex: 0xFFE0DE),
        emphasis: PrintColor = PrintPalette.standard.emphasis,
        positive: PrintColor = PrintPalette.standard.positive,
        negative: PrintColor = PrintPalette.standard.negative,
        caution: PrintColor = PrintPalette.standard.caution
    ) {
        self.paper = paper
        self.text = text
        self.secondaryText = secondaryText
        self.rule = rule
        self.headerFill = headerFill
        self.stripeFill = stripeFill
        self.noteFill = noteFill
        self.warningFill = warningFill
        self.problemFill = problemFill
        self.emphasis = emphasis
        self.positive = positive
        self.negative = negative
        self.caution = caution
    }

    /// The inks of a `PrintPalette`: the table header and stripes are bare paper (the Swiss look rules rows with hairlines instead of
    /// shading them), a note sits on the palette's fill, a warning on its caution tint and a problem on its negative tint.
    public init(palette: PrintPalette) {
        self.init(
            paper: palette.paper, text: palette.text, secondaryText: palette.secondaryText, rule: palette.rule,
            headerFill: palette.paper, stripeFill: palette.paper, noteFill: palette.fill, warningFill: palette.cautionFill,
            problemFill: palette.negativeFill, emphasis: palette.emphasis, positive: palette.positive, negative: palette.negative,
            caution: palette.caution)
    }

    /// The default inks.
    public static let standard = PrintInk()

    /// The ink a tone is drawn in. `PrintTone/neutral` is the secondary text.
    func ink(for tone: PrintTone) -> PrintColor {
        switch tone {
        case .neutral: secondaryText
        case .emphasis: emphasis
        case .positive: positive
        case .negative: negative
        case .caution: caution
        }
    }

    func ink(for rule: PrintRuleInk) -> PrintColor {
        switch rule {
        case .text: text
        case .secondaryText: secondaryText
        case .rule: self.rule
        case .emphasis: emphasis
        }
    }
    func fill(for severity: PrintSeverity) -> PrintColor {
        switch severity {
        case .note: noteFill
        case .warning: warningFill
        case .problem: problemFill
        }
    }

    /// The text colour for text over `background`: ``text`` when it reads, otherwise black or white.
    func text(on background: PrintColor) -> PrintColor {
        PrintColor.readableText(preferring: text, on: background)
    }
}

/// The label role: small tracked capitals in the secondary ink that name things (a key, a table header, a card's label).
///
/// A style with no label role (``PrintStyle/label`` is `nil`, the default) keeps the 0.9 look: keys in semibold body type and table
/// headers in semibold body type on a grey band. With one, keys, table headers and card labels all use it.
public struct PrintLabelStyle: Sendable, Hashable {
    /// The size in points. Never below the 8 pt floor the paginator keeps.
    public var size: Double
    /// Extra space between letters, in points.
    public var tracking: Double
    /// Whether the text is set in capitals.
    public var uppercase: Bool

    /// Creates a label style: 8 pt, 0.6 pt tracking, capitals.
    public init(size: Double = 8, tracking: Double = 0.6, uppercase: Bool = true) {
        self.size = size
        self.tracking = tracking
        self.uppercase = uppercase
    }
}

/// Which ink a rule is drawn in.
public enum PrintRuleInk: Sendable, Hashable, CaseIterable {
    /// The body ink: the heavy section rule of the Swiss look.
    case text
    /// The secondary ink.
    case secondaryText
    /// The rule ink: the light grey of a hairline.
    case rule
    /// The accent.
    case emphasis
}

/// Where a heading's rule sits.
public enum PrintRulePlacement: Sendable, Hashable {
    /// Across the top of the heading, as a section rule does on screen.
    case above
    /// Along the bottom of the heading.
    case below
}

/// A rule drawn with a heading: its weight, ink and place.
public struct PrintHeadingRule: Sendable, Hashable {
    /// The weight in points.
    public var weight: Double
    /// The ink.
    public var ink: PrintRuleInk
    /// Above or below the heading's text.
    public var placement: PrintRulePlacement
    /// The space between an ``PrintRulePlacement/above`` rule and the text, in points.
    public var gap: Double

    /// Creates a heading rule.
    public init(weight: Double, ink: PrintRuleInk = .text, placement: PrintRulePlacement = .above, gap: Double = 5) {
        self.weight = weight
        self.ink = ink
        self.placement = placement
        self.gap = gap
    }
}

/// The rule each heading level carries, if any.
///
/// ``legacy`` is the 0.9 look: a 0.75 pt line under a level 1 heading and nothing else. The Swiss look is a heavy ink rule above a
/// level 1 heading (the screen's 3 pt section rule).
public struct PrintHeadingRules: Sendable, Hashable {
    /// The rule of a level 1 heading (a section's title).
    public var level1: PrintHeadingRule?
    /// The rule of a level 2 heading.
    public var level2: PrintHeadingRule?
    /// The rule of a level 3 heading and every level below it.
    public var level3: PrintHeadingRule?

    /// Creates the rules for the three levels.
    public init(level1: PrintHeadingRule? = nil, level2: PrintHeadingRule? = nil, level3: PrintHeadingRule? = nil) {
        self.level1 = level1
        self.level2 = level2
        self.level3 = level3
    }

    /// The 0.9 look.
    public static let legacy = PrintHeadingRules(level1: PrintHeadingRule(weight: 0.75, ink: .rule, placement: .below, gap: 0))

    func rule(forLevel level: Int) -> PrintHeadingRule? {
        switch level {
        case ...1: level1
        case 2: level2
        default: level3
        }
    }
}

/// The rule weights the styled blocks use, in points.
public struct PrintRuleWeights: Sendable, Hashable {
    /// A hairline: the line between rows and above a card's footer.
    public var hairline: Double
    /// The heavy section rule: across the top of a card and a masthead.
    public var section: Double

    /// Creates weights.
    public init(hairline: Double = 0.5, section: Double = 3) {
        self.hairline = hairline
        self.section = section
    }

    /// 0.5 pt hairlines and a 3 pt section rule.
    public static let standard = PrintRuleWeights()
}

/// How a printed page looks: type, spacing and ink, as a small value. There is no dependency on any design-token package;
/// an adapter that fills this in from one belongs in the app.
///
/// ```swift
/// import SwiftPrintKitRenderer
///
/// var style = PrintStyle.standard
/// style.fontDesign = .serif
/// style.bodySize = 10
/// let exporter = PDFExporter(style: style)
/// ```
public struct PrintStyle: Sendable, Hashable {
    /// The typeface family.
    public var fontDesign: PrintFontDesign
    /// The size of body text and table cells at scale 1, in points. The paginator's nominal type size follows it.
    public var bodySize: Double
    /// The size of the page header and footer, in points. They are never scaled.
    public var captionSize: Double
    /// Space between a table cell's text and its edge, left and right, in points.
    public var cellInsetX: Double
    /// Space between a table cell's text and its edge, top and bottom, in points.
    public var cellInsetY: Double
    /// Space after each paragraph, in points.
    public var paragraphSpacing: Double
    /// Extra space between lines of wrapped text, in points.
    public var lineSpacing: Double
    /// The narrowest a table column is drawn, in points.
    public var minimumColumnWidth: Double
    /// The widest a table column is drawn before its text wraps, in points, unless the column gives a `widthHint`.
    public var maximumColumnWidth: Double
    /// Below this content width a key-value pair stacks its value under its key instead of beside it, in points.
    public var stackedPairWidth: Double
    /// The most of the width a key column may take, 0 to 1.
    public var keyColumnFraction: Double
    /// Whether each page carries the title, subtitle and "Page n of N" in its margins. They need a top and bottom margin of
    /// at least ``minimumFurnitureMargin``; a paper with less throws rather than overprint.
    public var showsPageFurniture: Bool
    /// The inks.
    public var ink: PrintInk
    /// The label role, or `nil` for the 0.9 look (semibold body type for keys and table headers).
    public var label: PrintLabelStyle?
    /// The rule each heading level carries. ``PrintHeadingRules/legacy`` by default.
    public var headingRules: PrintHeadingRules
    /// The weights of the hairline and the heavy section rule the styled blocks draw.
    public var rules: PrintRuleWeights
    /// The sizes of heading levels 1, 2 and 3 in points, or `nil` for multiples of the body size (1.45, 1.2 and 1.05 times).
    public var headingSizes: [Double]?
    /// The size of a masthead's title in points, or `nil` for twice the body size.
    public var titleSize: Double?

    /// Creates a style. Every default is a sensible printed-report value.
    public init(
        fontDesign: PrintFontDesign = .standard,
        bodySize: Double = 11,
        captionSize: Double = 8,
        cellInsetX: Double = 5,
        cellInsetY: Double = 3,
        paragraphSpacing: Double = 6,
        lineSpacing: Double = 1.5,
        minimumColumnWidth: Double = 40,
        maximumColumnWidth: Double = 260,
        stackedPairWidth: Double = 260,
        keyColumnFraction: Double = 0.4,
        showsPageFurniture: Bool = true,
        ink: PrintInk = .standard,
        label: PrintLabelStyle? = nil,
        headingRules: PrintHeadingRules = .legacy,
        rules: PrintRuleWeights = .standard,
        headingSizes: [Double]? = nil,
        titleSize: Double? = nil
    ) {
        self.fontDesign = fontDesign
        self.bodySize = bodySize
        self.captionSize = captionSize
        self.cellInsetX = cellInsetX
        self.cellInsetY = cellInsetY
        self.paragraphSpacing = paragraphSpacing
        self.lineSpacing = lineSpacing
        self.minimumColumnWidth = minimumColumnWidth
        self.maximumColumnWidth = maximumColumnWidth
        self.stackedPairWidth = stackedPairWidth
        self.keyColumnFraction = keyColumnFraction
        self.showsPageFurniture = showsPageFurniture
        self.ink = ink
        self.label = label
        self.headingRules = headingRules
        self.rules = rules
        self.headingSizes = headingSizes
        self.titleSize = titleSize
    }

    /// A style from the kit's plain values: sizes, rules and margins in `PrintMetrics`, inks in a `PrintPalette`.
    ///
    /// This is the Swiss print look: the label role, a heavy ink rule above a section heading, hairlines between table rows, bare paper
    /// behind table headers, and every tone drawn in its own ink. An adapter from a design-token package fills the two values in;
    /// nothing here depends on one.
    ///
    /// ```swift
    /// import SwiftPrintKit
    /// import SwiftPrintKitRenderer
    ///
    /// let style = PrintStyle(metrics: PrintMetrics(), palette: .standard)
    /// let exporter = PDFExporter(style: style)
    /// print(exporter.style.label != nil)   // true
    /// ```
    ///
    /// - Parameters:
    ///   - metrics: The numbers. The paper's margins are not part of a style: apply them with `PrintMetrics/apply(to:)`.
    ///   - palette: The inks.
    public init(metrics: PrintMetrics, palette: PrintPalette) {
        // The system face sets a line about 1.19 times its size; the rest of the leading is the line spacing.
        let natural = metrics.bodySize * 1.19
        self.init(
            fontDesign: PrintFontDesign(metrics.typeface), bodySize: metrics.bodySize, captionSize: metrics.captionSize,
            cellInsetX: metrics.baseline * 0.4, cellInsetY: metrics.baseline * 0.25, paragraphSpacing: metrics.baseline * 0.5,
            lineSpacing: max(0, metrics.bodyLeading - natural), ink: PrintInk(palette: palette),
            label: PrintLabelStyle(size: metrics.labelSize, tracking: metrics.labelTracking, uppercase: metrics.labelUppercase),
            headingRules: PrintHeadingRules(
                level1: PrintHeadingRule(weight: metrics.sectionRule, ink: .text, placement: .above, gap: metrics.baseline * 0.4)),
            rules: PrintRuleWeights(hairline: metrics.hairline, section: metrics.sectionRule),
            headingSizes: [metrics.headingSize * 1.25, metrics.headingSize, metrics.bodySize * 1.1], titleSize: metrics.titleSize)
    }

    /// The default style: 11 pt system type, neutral greys, page furniture on.
    public static let standard = PrintStyle()

    /// The smallest type this style sets in content, in points: the body, or the label when there is a label role. The paginator's
    /// legibility floor is taken against it, so no styled text is ever scaled below 8 pt.
    public var smallestContentSize: Double { min(bodySize, label?.size ?? bodySize) }

    /// The least top and bottom margin that holds one line of page furniture, in points.
    public var minimumFurnitureMargin: Double { captionSize * 1.6 }

    /// Whether the numbers are usable: finite, positive sizes, and a fraction between 0 and 1.
    var isUsable: Bool {
        let positives = [bodySize, captionSize, minimumColumnWidth, maximumColumnWidth, stackedPairWidth, rules.hairline, rules.section]
        + (label.map { [$0.size] } ?? []) + (headingSizes ?? []) + (titleSize.map { [$0] } ?? [])
        guard (label?.tracking ?? 0).isFinite, (label?.tracking ?? 0) >= 0 else { return false }
        guard positives.allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
        let others = [cellInsetX, cellInsetY, paragraphSpacing, lineSpacing]
        guard others.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return false }
        return maximumColumnWidth >= minimumColumnWidth && keyColumnFraction.isFinite && keyColumnFraction > 0 && keyColumnFraction <= 1
    }

    func font(_ size: Double, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: fontDesign.design)
    }

    func headingSize(level: Int) -> Double {
        if let sizes = headingSizes, sizes.count >= 3 { return sizes[min(max(level, 1), 3) - 1] }
        switch level {
        case ...1: return bodySize * 1.45
        case 2: return bodySize * 1.2
        default: return bodySize * 1.05
        }
    }
}

extension PrintColor {
    /// The SwiftUI colour, in sRGB.
    var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, opacity: 1)
    }
}
#endif
