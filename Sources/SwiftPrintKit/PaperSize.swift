import Foundation

/// Which way up a page is printed.
public enum PageOrientation: String, Sendable, Hashable, Codable {
    /// The page is taller than it is wide (for a paper whose `width` is less than its `height`).
    case portrait
    /// The page is turned on its side: the paper's `height` becomes the page's width.
    case landscape
}

/// The space kept clear around a page's content, in points.
public struct PageMargins: Sendable, Hashable, Codable {
    /// The top margin.
    public var top: Double
    /// The leading (left, in a left-to-right layout) margin.
    public var leading: Double
    /// The bottom margin.
    public var bottom: Double
    /// The trailing (right, in a left-to-right layout) margin.
    public var trailing: Double

    /// The margin applied by ``PaperSize`` presets: half an inch.
    public static let standard = PageMargins(all: 36)

    /// Creates margins from four separate values.
    public init(top: Double, leading: Double, bottom: Double, trailing: Double) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    /// Creates margins that are the same on every side.
    public init(all value: Double) {
        self.init(top: value, leading: value, bottom: value, trailing: value)
    }
}

/// A paper size: any width and height in points (1/72 inch), an orientation and margins.
///
/// Nothing in the package assumes a size. `width` and `height` are the paper's dimensions *as it sits in portrait*; choosing
/// ``PageOrientation/landscape`` swaps them, so `PaperSize.a4.landscape()` is 841.89 points wide. The layout is driven by
/// ``contentWidth`` and ``contentHeight`` (the page minus its margins), never by the paper's name.
///
/// ```swift
/// let paper = PaperSize.a4.landscape()
/// paper.contentWidth   // 841.89 - 72 = 769.89
/// ```
public struct PaperSize: Sendable, Hashable, Codable {
    /// A human-readable name, for reports ("A4", or "Custom").
    public var name: String
    /// The paper's width in points, in portrait.
    public var width: Double
    /// The paper's height in points, in portrait.
    public var height: Double
    /// Which way up the page is printed.
    public var orientation: PageOrientation
    /// The margins in points, measured on the page as printed (after any orientation swap).
    public var margins: PageMargins

    /// Creates a paper size.
    ///
    /// - Parameters:
    ///   - name: A name for reports.
    ///   - width: The width in points, in portrait.
    ///   - height: The height in points, in portrait.
    ///   - orientation: Portrait by default.
    ///   - margins: Half an inch on every side by default.
    public init(
        name: String = "Custom",
        width: Double,
        height: Double,
        orientation: PageOrientation = .portrait,
        margins: PageMargins = .standard
    ) {
        self.name = name
        self.width = width
        self.height = height
        self.orientation = orientation
        self.margins = margins
    }

    /// US Letter, 8.5 x 11 in.
    public static let usLetter = PaperSize(name: "US Letter", width: 612, height: 792)
    /// US Legal, 8.5 x 14 in.
    public static let legal = PaperSize(name: "US Legal", width: 612, height: 1008)
    /// Tabloid (Ledger), 11 x 17 in.
    public static let tabloid = PaperSize(name: "Tabloid", width: 792, height: 1224)
    /// ISO A3, 297 x 420 mm.
    public static let a3 = PaperSize(name: "A3", width: 841.89, height: 1190.55)
    /// ISO A4, 210 x 297 mm.
    public static let a4 = PaperSize(name: "A4", width: 595.28, height: 841.89)
    /// ISO A5, 148 x 210 mm.
    public static let a5 = PaperSize(name: "A5", width: 419.53, height: 595.28)

    /// The width of the page as printed, after the orientation swap.
    public var pageWidth: Double { orientation == .portrait ? width : height }
    /// The height of the page as printed, after the orientation swap.
    public var pageHeight: Double { orientation == .portrait ? height : width }

    /// The width available to content: the page width minus the leading and trailing margins, never negative.
    public var contentWidth: Double { max(0, pageWidth - margins.leading - margins.trailing) }
    /// The height available to content: the page height minus the top and bottom margins, never negative.
    public var contentHeight: Double { max(0, pageHeight - margins.top - margins.bottom) }

    /// This paper turned to landscape.
    public func landscape() -> PaperSize {
        var copy = self
        copy.orientation = .landscape
        return copy
    }

    /// This paper held in portrait.
    public func portrait() -> PaperSize {
        var copy = self
        copy.orientation = .portrait
        return copy
    }

    /// This paper with different margins.
    public func with(margins: PageMargins) -> PaperSize {
        var copy = self
        copy.margins = margins
        return copy
    }

    /// Whether the paper can hold any content: every dimension finite and positive, margins finite and not negative, and a
    /// content area left over.
    public var isUsable: Bool {
        let values = [width, height, margins.top, margins.leading, margins.bottom, margins.trailing]
        guard values.allSatisfy(\.isFinite) else { return false }
        guard width > 0, height > 0 else { return false }
        guard margins.top >= 0, margins.leading >= 0, margins.bottom >= 0, margins.trailing >= 0 else { return false }
        return contentWidth > 0 && contentHeight > 0
    }
}
