import Foundation

/// A slice of one block placed on one page.
public struct PrintPlacement: Sendable, Hashable {
    /// The section's index in the document.
    public var sectionIndex: Int
    /// The block's index in the section, or `nil` for the section's own heading.
    public var blockIndex: Int?
    /// The block's identifier.
    public var blockID: String
    /// The kind of block (see ``PrintBlock/kind``).
    public var kind: String
    /// The elements placed: table rows, paragraphs, pairs or fixed-page segments. A whole unsplit block is `0..<1`; a table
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
    /// The height this slice occupies, scale applied, in points.
    public var height: Double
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
