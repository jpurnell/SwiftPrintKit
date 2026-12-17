import Foundation

/// A slice of one block placed on one page.
public struct PrintPlacement: Sendable, Hashable {
    /// The section's index in the document.
    public var sectionIndex: Int
    /// The block's index in the section, or `nil` for the section's own heading.
    public var blockIndex: Int?
    /// For a block inside a ``PrintGroup``: its index in ``PrintGroup/flattened``. `nil` for every other block.
    public var memberIndex: Int? = nil
    /// The block's identifier.
    public var blockID: String
    /// The kind of block (see ``PrintBlock/kind``).
    public var kind: String
    /// The elements placed: table rows, paragraphs, pairs, cards or fixed-page segments. A whole unsplit block is `0..<1`; a table
    /// with no rows is `0..<0`.
    public var elements: Range<Int>
    /// Whether the table header is drawn at the top of this slice (every slice of a table; always `false` for other blocks).
    public var includesHeader: Bool
    /// Whether an earlier slice of the same block is on an earlier page.
    public var isContinuation: Bool
    /// The uniform scale to draw at: at most 1, at least the legibility floor.
    public var scale: Double
    /// The indices of the table columns drawn, in order (empty for other blocks).
    public var visibleColumns: [Int]
    /// The distance from the top of the content area, in points.
    public var y: Double
    /// The height this slice occupies, scale applied, in points. For a continued paragraph chunk this includes
    /// ``continuationMarkerHeight``.
    public var height: Double
    /// For a paragraph too long for one page: the Character offsets, into the one paragraph `elements` names, of the text this
    /// slice shows. `nil` for everything else, which shows its `elements` whole. Across the slices of one paragraph the ranges
    /// are contiguous, start at 0 and end at the paragraph's length, so no character is lost or repeated. See
    /// ``PrintParagraphs/text(at:characters:)``.
    public var textRange: Range<Int>? = nil
    /// The height reserved at the top of this slice for the "continued" marker the renderer draws, in points; 0 unless this is a
    /// later chunk of a split paragraph (``textRange`` starting above 0). Already part of ``height``.
    public var continuationMarkerHeight: Double = 0
    /// For a card grid: the columns the cards are laid out in on this page (the same on every slice of one grid). 0 for every other
    /// block, and for a grid planned as a table (see ``isTableFallback``).
    public var cardColumns: Int = 0
    /// Whether this slice is a card grid drawn as a table (``PrintCardFallback/table``): `elements` are card indices, one table row each.
    public var isTableFallback: Bool = false
    /// Whether this chunk ends inside a word, because a single word was longer than a line and had to be hard-broken. Never
    /// `true` otherwise: chunks break at sentence ends, then at word boundaries.
    public var endsMidWord: Bool = false

    /// Whether this slice continues a paragraph that began on an earlier page.
    public var continuesParagraph: Bool { (textRange?.lowerBound ?? 0) > 0 }
}

/// One page of the plan.
public struct PrintPage: Sendable, Hashable {
    /// The page number, from 1.
    public var number: Int
    /// What is on the page, top to bottom.
    public var placements: [PrintPlacement]
    /// The height used, in points.
    public var usedHeight: Double
}

/// What the paginator did to one block.
public struct BlockReport: Sendable, Hashable {
    /// The block's identifier (`<section id>#title` for a section's heading).
    public var blockID: String
    /// The kind of block.
    public var kind: String
    /// The uniform scale applied, 1 when none.
    public var scale: Double
    /// The titles of the table columns that were dropped, in the order they were dropped. Empty when none.
    public var droppedColumns: [String]
    /// The page numbers the block appears on, ascending.
    public var pages: [Int]
    /// Whether this heading sits alone on its page because the block after it needs a whole page. Always `false` for
    /// anything but a heading.
    public var isolatedHeading: Bool = false
    /// How many paragraphs of this block were too long for one page and were split into chunks. 0 for anything else.
    public var splitParagraphCount: Int = 0
    /// How many chunk boundaries fell inside a word, because one word was longer than a line. 0 almost always.
    public var hardBrokenWordCount: Int = 0
    /// For a card grid: the columns it was laid out in. 0 for every other block and for a grid drawn as a table.
    public var cardColumns: Int = 0
    /// Whether a card grid was too narrow for two columns and was drawn as a table (``PrintCardFallback/table``).
    public var usedTableFallback: Bool = false
    /// The identifier of the ``PrintGroup`` the block belongs to, or `nil`.
    public var groupID: String? = nil
}

/// What the paginator did, so nothing is dropped, shrunk or split without being said.
public struct PrintReport: Sendable, Hashable {
    /// The paper the plan is for.
    public var paper: PaperSize
    /// The number of pages.
    public var pageCount: Int
    /// One entry per block, in document order.
    public var blocks: [BlockReport]

    /// The blocks that were scaled below 1.
    public var scaledBlocks: [BlockReport] { blocks.filter { $0.scale < 1 } }
    /// The blocks that lost columns.
    public var blocksWithDroppedColumns: [BlockReport] { blocks.filter { !$0.droppedColumns.isEmpty } }
    /// The headings that sit alone on a page because the block they introduce needs a page of its own.
    public var isolatedHeadings: [BlockReport] { blocks.filter(\.isolatedHeading) }
    /// The blocks with a paragraph that was too long for one page and was split into chunks.
    public var splitParagraphs: [BlockReport] { blocks.filter { $0.splitParagraphCount > 0 } }
    /// The blocks where a single word was longer than a line, so a chunk boundary fell inside it.
    public var blocksWithHardBrokenWords: [BlockReport] { blocks.filter { $0.hardBrokenWordCount > 0 } }
    /// The identifiers of the groups whose members do not all sit on one page: groups too tall for any page.
    public var splitGroups: [String] {
        var pages: [String: Set<Int>] = [:]
        var order: [String] = []
        for block in blocks {
            guard let group = block.groupID else { continue }
            if pages[group] == nil { order.append(group) }
            pages[group, default: []].formUnion(block.pages)
        }
        return order.filter { (pages[$0]?.count ?? 0) > 1 }
    }
    /// The card grids, with the columns each used.
    public var cardGrids: [BlockReport] { blocks.filter { $0.kind == "cardGrid" } }
    /// The blocks that appear on more than one page.
    public var splitBlocks: [BlockReport] { blocks.filter { $0.pages.count > 1 } }
}

/// The result of pagination: the pages and the report.
public struct PrintPlan: Sendable, Hashable {
    /// The pages, in order.
    public var pages: [PrintPage]
    /// What was done to get them.
    public var report: PrintReport
}
