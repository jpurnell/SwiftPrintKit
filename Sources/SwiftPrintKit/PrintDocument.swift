import Foundation

/// A document to print: a title and ordered sections of blocks.
///
/// The document is pure data. It knows nothing about paper, fonts or SwiftUI; the ``Paginator`` decides where it breaks.
public struct PrintDocument: Sendable {
    /// The document's title (used by renderers for PDF attributes, not drawn by the paginator).
    public var title: String
    /// A line under the title in the page header (a scan date, a version). Empty draws none.
    public var subtitle: String
    /// The sections, in order.
    public var sections: [PrintSection]

    /// Creates a document.
    public init(title: String, subtitle: String = "", sections: [PrintSection]) {
        self.title = title
        self.subtitle = subtitle
        self.sections = sections
    }
}

/// A titled run of blocks.
public struct PrintSection: Sendable {
    /// A stable identifier used in reports and error messages.
    public var id: String
    /// The section's heading. An empty title draws no heading.
    public var title: String
    /// The blocks, in order.
    public var blocks: [PrintBlock]
    /// Whether the section begins on a fresh page.
    public var startsNewPage: Bool

    /// Creates a section.
    public init(id: String, title: String, blocks: [PrintBlock], startsNewPage: Bool = false) {
        self.id = id
        self.title = title
        self.blocks = blocks
        self.startsNewPage = startsNewPage
    }
}

/// One unit of content.
public enum PrintBlock: Sendable {
    /// A heading. Never the last thing on a page.
    case heading(PrintHeading)
    /// A table whose columns can be dropped by priority and whose rows can split across pages.
    case table(PrintTable)
    /// Prose, split between paragraphs.
    case paragraphs(PrintParagraphs)
    /// Label and value pairs, split between pairs.
    case keyValues(PrintKeyValues)
    /// A boxed note. Never split.
    case callout(PrintCallout)
    /// An opaque page the renderer draws, with a declared split policy.
    case fixedPage(PrintFixedPage)
    /// Cards in columns that reflow with the paper; whole rows, never a split card.
    case cardGrid(PrintCardGrid)
    /// The first-page title block: title, subtitle, counts and a heavy rule. Never split.
    case masthead(PrintMasthead)
    /// A run of blocks kept on one page when they fit one.
    case group(PrintGroup)

    /// The block's identifier.
    public var id: String {
        switch self {
        case .heading(let value): value.id
        case .table(let value): value.id
        case .paragraphs(let value): value.id
        case .keyValues(let value): value.id
        case .callout(let value): value.id
        case .fixedPage(let value): value.id
        case .cardGrid(let value): value.id
        case .masthead(let value): value.id
        case .group(let value): value.id
        }
    }

    /// A short word for the kind of block, used in reports and errors.
    public var kind: String {
        switch self {
        case .heading: "heading"
        case .table: "table"
        case .paragraphs: "paragraphs"
        case .keyValues: "keyValues"
        case .callout: "callout"
        case .fixedPage: "fixedPage"
        case .cardGrid: "cardGrid"
        case .masthead: "masthead"
        case .group: "group"
        }
    }
}

/// A heading block.
public struct PrintHeading: Sendable {
    /// The block's identifier.
    public var id: String
    /// The heading's text.
    public var text: String
    /// 1 is the largest.
    public var level: Int

    /// Creates a heading.
    public init(id: String, text: String, level: Int = 2) {
        self.id = id
        self.text = text
        self.level = level
    }
}

/// How much a table column matters when the page is too narrow.
public struct ColumnPriority: Sendable, Hashable, Comparable {
    /// The numeric priority: a larger value is kept longer.
    public var rawValue: Int

    /// Creates a priority from a number. A larger number is kept longer.
    public init(_ rawValue: Int) { self.rawValue = rawValue }

    /// A column that is never dropped.
    public static let required = ColumnPriority(Int.max)
    /// A column kept ahead of ``low`` and dropped after it.
    public static let normal = ColumnPriority(50)
    /// The first kind of column to go.
    public static let low = ColumnPriority(10)

    /// Orders by ``rawValue``.
    public static func < (lhs: ColumnPriority, rhs: ColumnPriority) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A table column.
public struct PrintColumn: Sendable {
    /// The column heading.
    public var title: String
    /// Dropped lowest first when the page is too narrow; ties drop the rightmost.
    public var priority: ColumnPriority
    /// A hint for the width the column wants, in points. The paginator never reads it; a ``PrintMeasuring`` may.
    public var widthHint: Double?

    /// Creates a column.
    public init(title: String, priority: ColumnPriority = .normal, widthHint: Double? = nil) {
        self.title = title
        self.priority = priority
        self.widthHint = widthHint
    }
}

/// A table block.
public struct PrintTable: Sendable {
    /// The block's identifier.
    public var id: String
    /// The columns, left to right.
    public var columns: [PrintColumn]
    /// The rows; each row has one string per column.
    public var rows: [[String]]
    /// How individual cells are drawn beyond their text: a tone, an outlined chip, a marker. Keyed by the row and column as written,
    /// so a style follows its column when reflow drops others. Styles never change what is measured by the paginator; the measurer
    /// sees them only as part of the table it is asked about.
    public var cellStyles: [PrintCellAddress: PrintCellStyle]

    /// Creates a table.
    public init(id: String, columns: [PrintColumn], rows: [[String]], cellStyles: [PrintCellAddress: PrintCellStyle] = [:]) {
        self.id = id
        self.columns = columns
        self.rows = rows
        self.cellStyles = cellStyles
    }
}

extension PrintTable {
    /// This table with only the columns at `visible` (indices into ``columns``, in the order given), each cell style moved to its column's
    /// new position and a style on a dropped column gone with it. An index that is not a column is ignored.
    public func keeping(columns visible: [Int]) -> PrintTable {
        let kept = visible.filter { columns.indices.contains($0) }
        var styles: [PrintCellAddress: PrintCellStyle] = [:]
        if !cellStyles.isEmpty {
            let positions = Dictionary(kept.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            for (address, style) in cellStyles {
                if let position = positions[address.column] { styles[PrintCellAddress(row: address.row, column: position)] = style }
            }
        }
        return PrintTable(
            id: id, columns: kept.map { columns[$0] },
            rows: rows.map { row in kept.compactMap { row.indices.contains($0) ? row[$0] : nil } }, cellStyles: styles)
    }
}

/// A paragraphs block.
public struct PrintParagraphs: Sendable {
    /// The block's identifier.
    public var id: String
    /// The paragraphs, in order.
    public var paragraphs: [String]
    /// Whether the last paragraph stays on the page of the first slice of the block after it (a paragraph that introduces a list).
    /// When the pair fits no page the blocks flow as if this were `false`; nothing throws.
    public var keepWithNext: Bool

    /// Creates a paragraphs block.
    public init(id: String, paragraphs: [String], keepWithNext: Bool = false) {
        self.id = id
        self.paragraphs = paragraphs
        self.keepWithNext = keepWithNext
    }

    /// The text of one paragraph, or of the part of it a split slice shows.
    ///
    /// - Parameters:
    ///   - index: The paragraph's index.
    ///   - characters: Character offsets into the paragraph (``PrintPlacement/textRange``), or `nil` for all of it.
    /// - Returns: The text; empty when `index` is out of range. Offsets are clamped to the paragraph.
    public func text(at index: Int, characters: Range<Int>? = nil) -> String {
        guard paragraphs.indices.contains(index) else { return "" }
        let text = paragraphs[index]
        guard let characters else { return text }
        let count = text.count
        let lower = min(max(characters.lowerBound, 0), count)
        let upper = min(max(characters.upperBound, lower), count)
        let start = text.index(text.startIndex, offsetBy: lower)
        let end = text.index(start, offsetBy: upper - lower)
        return String(text[start..<end])
    }
}

/// A label and a value.
public struct PrintKeyValue: Sendable, Hashable {
    /// The label.
    public var key: String
    /// The value.
    public var value: String
    /// When set, the value is drawn as an outlined chip in this tone (its words are the value, so grayscale loses nothing).
    public var chipTone: PrintTone?

    /// Creates a pair.
    public init(key: String, value: String, chipTone: PrintTone? = nil) {
        self.key = key
        self.value = value
        self.chipTone = chipTone
    }
}

/// A key-value block.
public struct PrintKeyValues: Sendable {
    /// The block's identifier.
    public var id: String
    /// The pairs, in order.
    public var pairs: [PrintKeyValue]
    /// Whether the last pair stays on the page of the first slice of the block after it. See ``PrintParagraphs/keepWithNext``.
    public var keepWithNext: Bool

    /// Creates a key-value block.
    public init(id: String, pairs: [PrintKeyValue], keepWithNext: Bool = false) {
        self.id = id
        self.pairs = pairs
        self.keepWithNext = keepWithNext
    }
}

/// How serious a callout is. A renderer prints it as a word as well as any colour, so a black-and-white printout loses nothing.
public enum PrintSeverity: String, Sendable, Hashable, Codable, CaseIterable {
    /// Information.
    case note
    /// Something the reader should check.
    case warning
    /// Something is wrong or missing.
    case problem

    /// The word printed with the callout: "Note", "Warning" or "Problem".
    public var label: String {
        switch self {
        case .note: "Note"
        case .warning: "Warning"
        case .problem: "Problem"
        }
    }
}

/// A callout block: a boxed note that is never split.
public struct PrintCallout: Sendable {
    /// The block's identifier.
    public var id: String
    /// The note's text.
    public var text: String
    /// How serious it is.
    public var severity: PrintSeverity

    /// Creates a callout.
    public init(id: String, text: String, severity: PrintSeverity = .note) {
        self.id = id
        self.text = text
        self.severity = severity
    }
}

/// How a fixed page may be divided when it cannot be scaled to fit.
public enum FixedPageSplit: Sendable, Hashable {
    /// The page is atomic: if it cannot be scaled to fit within the legibility floor, printing throws
    /// ``PrintError/cannotFit(block:minimumScale:)``.
    case never
    /// The page has this many ordered segments (for example its sections) and may break between any two of them.
    case segments(Int)
}

/// A page the renderer draws itself: an opaque payload plus the policy that says how it may be split.
///
/// The paginator never looks inside `payload`; it only asks a ``PrintMeasuring`` how big the page (or a segment of it) is.
public struct PrintFixedPage: Sendable {
    /// The block's identifier.
    public var id: String
    /// What the renderer draws. Opaque to the paginator.
    public var payload: any Sendable
    /// How the page may be split.
    public var split: FixedPageSplit
    /// The smallest type size in the payload at scale 1, in points. `nil` uses ``PaginationOptions/nominalTypeSize``.
    public var nominalTypeSize: Double?

    /// Creates a fixed page.
    public init(id: String, payload: any Sendable, split: FixedPageSplit = .never, nominalTypeSize: Double? = nil) {
        self.id = id
        self.payload = payload
        self.split = split
        self.nominalTypeSize = nominalTypeSize
    }
}
