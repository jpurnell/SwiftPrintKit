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
        problemFill: PrintColor = PrintColor(hex: 0xFFE0DE)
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
    }

    /// The default inks.
    public static let standard = PrintInk()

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
        ink: PrintInk = .standard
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
    }

    /// The default style: 11 pt system type, neutral greys, page furniture on.
    public static let standard = PrintStyle()

    /// The least top and bottom margin that holds one line of page furniture, in points.
    public var minimumFurnitureMargin: Double { captionSize * 1.6 }

    /// Whether the numbers are usable: finite, positive sizes, and a fraction between 0 and 1.
    var isUsable: Bool {
        let positives = [bodySize, captionSize, minimumColumnWidth, maximumColumnWidth, stackedPairWidth]
        guard positives.allSatisfy({ $0.isFinite && $0 > 0 }) else { return false }
        let others = [cellInsetX, cellInsetY, paragraphSpacing, lineSpacing]
        guard others.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return false }
        return maximumColumnWidth >= minimumColumnWidth && keyColumnFraction.isFinite && keyColumnFraction > 0 && keyColumnFraction <= 1
    }

    func font(_ size: Double, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: fontDesign.design)
    }

    func headingSize(level: Int) -> Double {
        switch level {
        case ...1: bodySize * 1.45
        case 2: bodySize * 1.2
        default: bodySize * 1.05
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
