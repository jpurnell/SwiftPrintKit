import Foundation

/// What a status says, as a tone. The renderer draws it as an ink and, where asked, a marker shape; a tone is never the only carrier:
/// a chip always prints its words, and each tone owns a different marker shape, so a grayscale printout loses nothing.
public enum PrintTone: String, Sendable, Hashable, Codable, CaseIterable {
    /// No judgement: the secondary ink.
    case neutral
    /// The one state that matters: the accent.
    case emphasis
    /// Favourable.
    case positive
    /// Unfavourable.
    case negative
    /// Needs a look.
    case caution

    /// The shape this tone's marker is drawn in. Distinct per tone.
    public var markerShape: PrintMarkerShape {
        switch self {
        case .neutral: .ring
        case .emphasis: .diamond
        case .positive: .circle
        case .negative: .square
        case .caution: .triangle
        }
    }
}

/// The shape of a status marker, drawn as a vector shape (never a text glyph, so it adds nothing to the extracted text).
public enum PrintMarkerShape: String, Sendable, Hashable, Codable, CaseIterable {
    /// A filled circle.
    case circle
    /// An outlined circle.
    case ring
    /// A filled square.
    case square
    /// A filled triangle.
    case triangle
    /// A filled diamond.
    case diamond
}

/// A small shape before a cell's or a chip's words.
public enum PrintMarker: Sendable, Hashable {
    /// The shape the cell's tone owns (``PrintTone/markerShape``).
    case tone
    /// A particular shape.
    case shape(PrintMarkerShape)
}

/// An outlined chip: a status as words, outlined in the tone's ink. The words are always printed.
public struct PrintChip: Sendable, Hashable {
    /// The words.
    public var text: String
    /// What the outline says.
    public var tone: PrintTone
    /// An optional marker before the words.
    public var marker: PrintMarker?

    /// Creates a chip.
    public init(_ text: String, tone: PrintTone = .neutral, marker: PrintMarker? = nil) {
        self.text = text
        self.tone = tone
        self.marker = marker
    }
}

/// How one table cell is drawn beyond its text.
public struct PrintCellStyle: Sendable, Hashable {
    /// The tone the cell's text is set in (kept readable on the row's fill), or `nil` for the ordinary ink.
    public var tone: PrintTone?
    /// Whether the text is drawn as an outlined chip in ``tone``.
    public var chip: Bool
    /// A marker before the text.
    public var marker: PrintMarker?

    /// Creates a cell style.
    public init(tone: PrintTone? = nil, chip: Bool = false, marker: PrintMarker? = nil) {
        self.tone = tone
        self.chip = chip
        self.marker = marker
    }

    /// The cell's text as an outlined chip in a tone.
    public static func chip(_ tone: PrintTone, marker: PrintMarker? = nil) -> PrintCellStyle {
        PrintCellStyle(tone: tone, chip: true, marker: marker)
    }

    /// The cell's text in a tone's ink (no outline).
    public static func tinted(_ tone: PrintTone, marker: PrintMarker? = nil) -> PrintCellStyle {
        PrintCellStyle(tone: tone, chip: false, marker: marker)
    }
}

/// Where a table cell is: its row and its column, in the table as the caller wrote it (before any column is dropped).
public struct PrintCellAddress: Sendable, Hashable {
    /// The row, from 0.
    public var row: Int
    /// The column, from 0.
    public var column: Int

    /// Creates an address.
    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }
}

/// One card of a card grid: a label, a title, a chip, a description and a footer, any of which may be absent but the title.
public struct PrintCard: Sendable, Hashable {
    /// The small label above the title ("#13"), in the label role.
    public var label: String?
    /// The title.
    public var title: String
    /// A line or two under the title, in the secondary ink.
    public var description: String?
    /// The status chip, drawn at the label's trailing edge.
    public var chip: PrintChip?
    /// The footer, set off by a hairline ("Builds on SwiftCLIKit").
    public var footer: String?

    /// Creates a card.
    public init(label: String? = nil, title: String, description: String? = nil, chip: PrintChip? = nil, footer: String? = nil) {
        self.label = label
        self.title = title
        self.description = description
        self.chip = chip
        self.footer = footer
    }
}

/// How many columns a card grid asks for on each class of paper. The width can lower the count, never raise it.
public struct PrintCardColumns: Sendable, Hashable {
    /// The columns on compact paper.
    public var compact: Int
    /// The columns on standard paper.
    public var standard: Int
    /// The columns on large paper.
    public var large: Int

    /// Creates a request per class.
    public init(compact: Int, standard: Int, large: Int) {
        self.compact = compact
        self.standard = standard
        self.large = large
    }

    /// The same request for every class.
    public init(all count: Int) {
        self.init(compact: count, standard: count, large: count)
    }

    /// Two on compact paper, three on standard, four on large.
    public static let `default` = PrintCardColumns(compact: 2, standard: 3, large: 4)

    /// The request for a class.
    public func count(for paperClass: PaperClass) -> Int {
        switch paperClass {
        case .compact: compact
        case .standard: standard
        case .large: large
        }
    }
}

/// What a card grid does when the paper is too narrow for two columns.
public enum PrintCardFallback: Sendable, Hashable {
    /// One card per row, full width.
    case singleColumn
    /// The cards become the rows of a table (``PrintCardGrid/asTable()``), which reflows by priority like any table.
    case table
}

/// A grid of cards: N columns of cards that reflow with the paper, never split a card across pages and keep reading order.
///
/// The paginator chooses the column count: the class's request (``columns``) limited to what the content width holds at
/// ``minimumCardWidth`` and ``gutter``, and at least 1. Cards run row by row, left to right. A row is as tall as its tallest card,
/// and a page break falls between rows. When only one column fits, ``narrowFallback`` decides between a single column and a table.
///
/// ```swift
/// let grid = PrintCardGrid(id: "gaps", cards: [
///     PrintCard(label: "#13", title: "Design tokens", description: "Shared colour, type and spacing.",
///               chip: PrintChip("Open", tone: .emphasis), footer: "Builds on SwiftCLIKit"),
/// ])
/// let block = PrintBlock.cardGrid(grid)
/// ```
public struct PrintCardGrid: Sendable, Hashable {
    /// The block's identifier.
    public var id: String
    /// The cards, in reading order.
    public var cards: [PrintCard]
    /// The columns asked for on each paper class.
    public var columns: PrintCardColumns
    /// The narrowest a card may be before the grid uses fewer columns, in points.
    public var minimumCardWidth: Double
    /// The space between cards, across and down, in points.
    public var gutter: Double
    /// What to do when only one column fits.
    public var narrowFallback: PrintCardFallback
    /// The column count a measurer must lay the grid out in, when the paginator has fixed it. `nil` in a grid a caller writes.
    public private(set) var pinnedColumns: Int?

    /// Creates a grid.
    ///
    /// - Parameters:
    ///   - id: The block's identifier.
    ///   - cards: The cards.
    ///   - columns: The columns per paper class. Two, three and four by default.
    ///   - minimumCardWidth: The narrowest a card may be, 150 pt by default.
    ///   - gutter: The space between cards, 16 pt by default.
    ///   - narrowFallback: What to do when one column is all that fits. A single column by default.
    public init(
        id: String, cards: [PrintCard], columns: PrintCardColumns = .default, minimumCardWidth: Double = 150, gutter: Double = 16,
        narrowFallback: PrintCardFallback = .singleColumn
    ) {
        self.id = id
        self.cards = cards
        self.columns = columns
        self.minimumCardWidth = minimumCardWidth
        self.gutter = gutter
        self.narrowFallback = narrowFallback
        self.pinnedColumns = nil
    }

    /// The columns the grid uses in a content width, on a class of paper: the class's request, at most what the width holds, at
    /// least 1. A pinned grid answers its pinned count. A non-finite or non-positive width gives 1.
    public func columnCount(contentWidth: Double, paperClass: PaperClass) -> Int {
        if let pinnedColumns { return max(1, pinnedColumns) }
        guard contentWidth.isFinite, contentWidth > 0 else { return 1 }
        let requested = max(1, columns.count(for: paperClass))
        let step = max(minimumCardWidth, 1) + max(gutter, 0)
        // How many cards of the minimum width, with a gutter between each pair, fit the width.
        let fitting = ((contentWidth + max(gutter, 0)) / step).rounded(.down)
        guard fitting.isFinite, fitting >= 1, let fits = Int(exactly: fitting) else { return 1 }
        return min(requested, fits)
    }

    /// This grid with its column count fixed, as a measurer is given it.
    public func pinned(columns count: Int) -> PrintCardGrid {
        var copy = self
        copy.pinnedColumns = max(1, count)
        return copy
    }

    /// The width of one card in a content width and a column count, in points.
    public func cardWidth(contentWidth: Double, columns count: Int) -> Double {
        let columns = Double(max(1, count))
        return max(0, (contentWidth - max(gutter, 0) * (columns - 1)) / columns)
    }

    /// The cards as the rows of a table, in order: Label, Title, Status (the chip, drawn as one), Description and Footer, each only
    /// when some card has it. The table has the grid's identifier.
    public func asTable() -> PrintTable {
        let hasLabel = cards.contains { $0.label != nil }
        let hasChip = cards.contains { $0.chip != nil }
        let hasDescription = cards.contains { $0.description != nil }
        let hasFooter = cards.contains { $0.footer != nil }
        var columns: [PrintColumn] = []
        if hasLabel { columns.append(PrintColumn(title: "Label", priority: .normal)) }
        columns.append(PrintColumn(title: "Title", priority: .required))
        if hasChip { columns.append(PrintColumn(title: "Status", priority: ColumnPriority(60))) }
        if hasDescription { columns.append(PrintColumn(title: "Description", priority: .low)) }
        if hasFooter { columns.append(PrintColumn(title: "Footer", priority: ColumnPriority(20))) }
        var rows: [[String]] = []
        var styles: [PrintCellAddress: PrintCellStyle] = [:]
        for (row, card) in cards.enumerated() {
            var cells: [String] = []
            if hasLabel { cells.append(card.label ?? "") }
            cells.append(card.title)
            if hasChip {
                cells.append(card.chip?.text ?? "")
                if let chip = card.chip {
                    styles[PrintCellAddress(row: row, column: cells.count - 1)] = .chip(chip.tone, marker: chip.marker)
                }
            }
            if hasDescription { cells.append(card.description ?? "") }
            if hasFooter { cells.append(card.footer ?? "") }
            rows.append(cells)
        }
        return PrintTable(id: id, columns: columns, rows: rows, cellStyles: styles)
    }
}

/// One figure in a masthead's counts row: a value over a label.
public struct PrintMastheadFact: Sendable, Hashable {
    /// The small label ("Packages").
    public var label: String
    /// The figure ("105").
    public var value: String

    /// Creates a fact.
    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

/// The first-page block of a report: the title large, a subtitle, a row of counts and a heavy rule. It is in addition to the repeating
/// page header, and it is never split.
public struct PrintMasthead: Sendable, Hashable {
    /// The block's identifier.
    public var id: String
    /// The title.
    public var title: String
    /// A line under the title in the secondary ink. Empty draws none.
    public var subtitle: String
    /// The counts row. Empty draws none.
    public var facts: [PrintMastheadFact]

    /// Creates a masthead.
    public init(id: String, title: String, subtitle: String = "", facts: [PrintMastheadFact] = []) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.facts = facts
    }
}

/// A run of blocks kept on one page: when the whole group fits a page it is never split, and a new page starts if the room left is
/// too small; a group too tall for any page flows under the usual rules and is reported in ``PrintReport/splitGroups``.
///
/// Use it for a record whose parts mean little apart (a gap's heading, its prose and its facts). Groups nest by flattening: a group
/// inside a group joins its members to the outer one.
public struct PrintGroup: Sendable {
    /// The group's identifier, named in the report.
    public var id: String
    /// The members, in order.
    public var blocks: [PrintBlock]

    /// Creates a group.
    public init(id: String, blocks: [PrintBlock]) {
        self.id = id
        self.blocks = blocks
    }

    /// The members with any nested group replaced by its members, in order. A placement's ``PrintPlacement/memberIndex`` indexes this.
    public var flattened: [PrintBlock] {
        blocks.flatMap { block -> [PrintBlock] in
            if case .group(let inner) = block { return inner.flattened }
            return [block]
        }
    }
}
