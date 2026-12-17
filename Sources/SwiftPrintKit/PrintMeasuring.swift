import Foundation

/// A size in points.
public struct PrintSize: Sendable, Hashable {
    /// The width in points.
    public var width: Double
    /// The height in points.
    public var height: Double

    /// Creates a size.
    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

/// Which part of a block is being measured.
public enum BlockPart: Sendable, Hashable {
    /// The whole block. `width` of the answer is the width the block needs (a table's natural width); `height` its total.
    case whole
    /// A table's header row.
    case header
    /// One row of a table, one paragraph, one key-value pair, or one segment of a fixed page, by index.
    case element(Int)
}

/// Measures blocks. The paginator never guesses how text lays out; it asks this.
///
/// The real implementation asks SwiftUI (hosting or `ImageRenderer`) and so is main-actor bound; it lives in the renderer
/// target. Tests use ``FixedPrintMeasuring``. Measurements must be deterministic for a given block, part and width.
public protocol PrintMeasuring: Sendable {
    /// The size of a part of a block when laid out in `width` points.
    ///
    /// For a table the paginator passes a block that already has the dropped columns removed.
    func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize
}

/// A deterministic ``PrintMeasuring`` for tests and previews: it computes sizes from the model with simple fixed rules, and
/// lets a test pin any block's sizes exactly.
///
/// Rules, in points:
/// - A heading is `headingHeight` tall.
/// - A table is as wide as the sum of its columns' `widthHint` (``defaultColumnWidth`` where absent); its header is
///   `headerHeight` tall and each row `rowHeight`.
/// - Prose and callout text wrap at `characterWidth` per character and cost `lineHeight` per line.
/// - A key-value pair is `pairHeight` tall.
/// - A card is `cardChrome` tall plus its title's text height at the card's width; a masthead is `mastheadHeight`; a group is never
///   measured (its members are).
/// - A fixed page is `fixedPageSize` (or the entry in `pageSizes`); its segments split the height evenly.
///
/// Any element height can be overridden by block identifier in `elementHeights`, and any block's whole size by `wholeSizes`.
public struct FixedPrintMeasuring: PrintMeasuring {
    /// The height of a heading.
    public var headingHeight: Double
    /// The height of a table header.
    public var headerHeight: Double
    /// The height of a table row.
    public var rowHeight: Double
    /// The height of a key-value pair.
    public var pairHeight: Double
    /// The width of one character of prose.
    public var characterWidth: Double
    /// The height of one line of prose.
    public var lineHeight: Double
    /// The width of a column with no `widthHint`.
    public var defaultColumnWidth: Double
    /// The height of a card besides its title: rule, label, padding and footer.
    public var cardChrome: Double
    /// The height of a masthead.
    public var mastheadHeight: Double
    /// The size of a fixed page with no entry in `pageSizes`.
    public var fixedPageSize: PrintSize
    /// Per-block element heights, keyed by block identifier: row, paragraph, pair or segment heights, in order.
    public var elementHeights: [String: [Double]]
    /// Per-block whole sizes, keyed by block identifier. For a table this pins the natural width before column dropping.
    public var wholeSizes: [String: PrintSize]

    /// Creates a measurer; every rule has a default so a test names only what it cares about.
    public init(
        headingHeight: Double = 24,
        headerHeight: Double = 20,
        rowHeight: Double = 18,
        pairHeight: Double = 16,
        characterWidth: Double = 6,
        lineHeight: Double = 14,
        defaultColumnWidth: Double = 80,
        cardChrome: Double = 40,
        mastheadHeight: Double = 96,
        fixedPageSize: PrintSize = PrintSize(width: 500, height: 400),
        elementHeights: [String: [Double]] = [:],
        wholeSizes: [String: PrintSize] = [:]
    ) {
        self.headingHeight = headingHeight
        self.headerHeight = headerHeight
        self.rowHeight = rowHeight
        self.pairHeight = pairHeight
        self.characterWidth = characterWidth
        self.lineHeight = lineHeight
        self.defaultColumnWidth = defaultColumnWidth
        self.cardChrome = cardChrome
        self.mastheadHeight = mastheadHeight
        self.fixedPageSize = fixedPageSize
        self.elementHeights = elementHeights
        self.wholeSizes = wholeSizes
    }

    /// Measures a part of a block by the rules above.
    public func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        switch block {
        case .heading:
            return PrintSize(width: width, height: headingHeight)
        case .table(let table):
            return measureTable(table, part: part)
        case .paragraphs(let value):
            return measureElements(id: value.id, count: value.paragraphs.count, part: part, width: width) { index in
                textHeight(value.paragraphs[index], width: width)
            }
        case .keyValues(let value):
            return measureElements(id: value.id, count: value.pairs.count, part: part, width: width) { _ in pairHeight }
        case .callout(let value):
            if let pinned = wholeSizes[value.id] { return pinned }
            return PrintSize(width: width, height: textHeight(value.text, width: width))
        case .fixedPage(let value):
            return measureFixedPage(value, part: part)
        case .cardGrid(let grid):
            return measureCards(grid, part: part, width: width)
        case .masthead(let value):
            return PrintSize(width: width, height: wholeSizes[value.id]?.height ?? mastheadHeight)
        case .group:
            return PrintSize(width: width, height: 0)
        }
    }

    private func measureCards(_ grid: PrintCardGrid, part: BlockPart, width: Double) -> PrintSize {
        let columns = max(1, grid.pinnedColumns ?? 1)
        let cardWidth = grid.cardWidth(contentWidth: width, columns: columns)
        func height(_ index: Int) -> Double {
            if let pinned = elementHeights[grid.id]?[safe: index] { return pinned }
            guard grid.cards.indices.contains(index) else { return 0 }
            return cardChrome + textHeight(grid.cards[index].title, width: max(cardWidth - 16, 1))
        }
        switch part {
        case .header:
            return PrintSize(width: width, height: 0)
        case .element(let index):
            return PrintSize(width: cardWidth, height: height(index))
        case .whole:
            var total = 0.0
            var row = 0
            while row < grid.cards.count {
                let end = min(row + columns, grid.cards.count)
                total += (row..<end).map(height).max() ?? 0
                row = end
            }
            return PrintSize(width: width, height: total)
        }
    }

    private func textHeight(_ text: String, width: Double) -> Double {
        guard characterWidth > 0, width.isFinite, width > 0,
              let fitting = Int(exactly: (width / characterWidth).rounded(.down))
        else { return lineHeight }
        let perLine = max(1, fitting)
        let lines = max(1, (text.count + perLine - 1) / perLine)
        return Double(lines) * lineHeight
    }

    private func measureTable(_ table: PrintTable, part: BlockPart) -> PrintSize {
        let natural = table.columns.reduce(0) { $0 + ($1.widthHint ?? defaultColumnWidth) }
        switch part {
        case .header:
            return PrintSize(width: natural, height: headerHeight)
        case .element(let index):
            return PrintSize(width: natural, height: elementHeights[table.id]?[safe: index] ?? rowHeight)
        case .whole:
            let rows = table.rows.indices.reduce(0.0) { $0 + (elementHeights[table.id]?[safe: $1] ?? rowHeight) }
            return PrintSize(width: wholeSizes[table.id]?.width ?? natural, height: headerHeight + rows)
        }
    }

    private func measureElements(
        id: String, count: Int, part: BlockPart, width: Double, natural: (Int) -> Double
    ) -> PrintSize {
        func height(_ index: Int) -> Double { elementHeights[id]?[safe: index] ?? natural(index) }
        switch part {
        case .header:
            return PrintSize(width: width, height: 0)
        case .element(let index):
            return PrintSize(width: width, height: height(index))
        case .whole:
            return PrintSize(width: wholeSizes[id]?.width ?? width, height: (0..<count).reduce(0.0) { $0 + height($1) })
        }
    }

    private func measureFixedPage(_ page: PrintFixedPage, part: BlockPart) -> PrintSize {
        let whole = wholeSizes[page.id] ?? fixedPageSize
        switch part {
        case .whole, .header:
            return whole
        case .element(let index):
            if let pinned = elementHeights[page.id]?[safe: index] { return PrintSize(width: whole.width, height: pinned) }
            guard case .segments(let count) = page.split, count > 0 else { return whole }
            return PrintSize(width: whole.width, height: whole.height / Double(count))
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
