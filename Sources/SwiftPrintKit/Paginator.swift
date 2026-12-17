import Foundation

/// Tuning for ``Paginator``.
public struct PaginationOptions: Sendable, Hashable {
    /// The type size of ordinary content at scale 1, in points.
    public var nominalTypeSize: Double
    /// The smallest effective type size a block may be scaled down to, in points. The legibility floor.
    public var minimumTypeSize: Double
    /// The most pages a document may take before pagination throws ``PrintError/tooManyPages(limit:)``.
    public var pageLimit: Int
    /// The vertical gap between two placements on a page, in points.
    public var blockSpacing: Double
    /// The height reserved above each later chunk of a split paragraph for the "continued" marker, in points.
    public var continuationMarkerHeight: Double

    /// Creates options. Defaults: 11 pt content, an 8 pt floor, a 60 page ceiling, 8 pt between blocks, a 12 pt continuation marker.
    public init(
        nominalTypeSize: Double = 11, minimumTypeSize: Double = 8, pageLimit: Int = 60, blockSpacing: Double = 8,
        continuationMarkerHeight: Double = 12
    ) {
        self.continuationMarkerHeight = continuationMarkerHeight
        self.nominalTypeSize = nominalTypeSize
        self.minimumTypeSize = minimumTypeSize
        self.pageLimit = pageLimit
        self.blockSpacing = blockSpacing
    }

    /// The smallest uniform scale for content of the given nominal type size: `minimumTypeSize / nominal`, never above 1.
    ///
    /// - Parameter nominal: The content's type size at scale 1; it must be finite and positive.
    /// - Throws: ``PrintError/invalidOptions(_:)`` when it is not.
    func floorScale(nominal: Double) throws -> Double {
        guard nominal.isFinite, nominal > 0 else {
            throw PrintError.invalidOptions("a nominal type size must be finite and positive")
        }
        return min(1, minimumTypeSize / nominal)
    }

    func validate() throws {
        guard nominalTypeSize.isFinite, nominalTypeSize > 0 else {
            throw PrintError.invalidOptions("nominalTypeSize must be finite and positive")
        }
        guard minimumTypeSize.isFinite, minimumTypeSize > 0 else {
            throw PrintError.invalidOptions("minimumTypeSize must be finite and positive")
        }
        guard pageLimit >= 1 else { throw PrintError.invalidOptions("pageLimit must be at least 1") }
        guard blockSpacing.isFinite, blockSpacing >= 0 else {
            throw PrintError.invalidOptions("blockSpacing must be finite and not negative")
        }
        guard continuationMarkerHeight.isFinite, continuationMarkerHeight >= 0 else {
            throw PrintError.invalidOptions("continuationMarkerHeight must be finite and not negative")
        }
    }
}

/// Lays a document out on pages: reflow, then scale within a legibility floor, then paginate.
///
/// The three steps, in this order, for each block:
/// 1. **Reflow.** A table drops its lowest-priority columns until it fits the content width. Dropped columns are reported.
/// 2. **Scale.** A block still too wide, or an unsplittable block still too tall, is scaled uniformly: never above 1, never
///    below the floor (``PaginationOptions/minimumTypeSize`` over the block's nominal type size).
/// 3. **Paginate.** A block that is too long flows: tables split only between rows, with the header repeated; prose between
///    paragraphs; key-value lists between pairs; a fixed page along its declared segments. A paragraph too tall for a page even
///    at the floor scale is split into chunks, at sentence ends first, then word boundaries, then (only for a word longer than a
///    line) inside the word, never leaving a lone line at either end of a chunk; each later chunk reserves
///    ``PaginationOptions/continuationMarkerHeight`` for the renderer's "(continued)". See ``PrintPlacement/textRange``.
///
/// Nothing is truncated or dropped silently. What cannot be done throws a ``PrintError``; what was done is in the
/// ``PrintReport``. A heading is never the last thing on a page, with one exception: when a heading and the block after it
/// cannot share any page (the block needs a whole page by itself), the heading sits alone on a page and the block takes the
/// next. That is reported in ``PrintReport/isolatedHeadings``; a block that cannot fit even alone still throws.
///
/// ```swift
/// let note = PrintCallout(id: "note", text: "Quarterly figures.")
/// let document = PrintDocument(
///     title: "Report", sections: [PrintSection(id: "s", title: "Summary", blocks: [.callout(note)])])
/// let paginator = Paginator(measuring: FixedPrintMeasuring())
/// let plan = try paginator.paginate(document, on: PaperSize.a4.landscape())
/// print(plan.report.pageCount)
/// ```
public struct Paginator: Sendable {
    private let measuring: any PrintMeasuring
    private let options: PaginationOptions

    /// Creates a paginator.
    ///
    /// - Parameters:
    ///   - measuring: Measures blocks. The renderer supplies the real one; tests use ``FixedPrintMeasuring``.
    ///   - options: The floor, the ceiling and the spacing.
    public init(measuring: any PrintMeasuring, options: PaginationOptions = PaginationOptions()) {
        self.measuring = measuring
        self.options = options
    }

    /// Plans the pages for a document.
    ///
    /// - Parameters:
    ///   - document: What to print.
    ///   - paper: The paper, orientation and margins. The layout follows its ``PaperSize/contentWidth``.
    /// - Returns: The pages and a report of the scale, dropped columns and splits.
    /// - Throws: ``PrintError``.
    public func paginate(_ document: PrintDocument, on paper: PaperSize) throws -> PrintPlan {
        try options.validate()
        guard paper.isUsable else {
            throw PrintError.invalidPaper("\(paper.name) leaves no content area (\(paper.contentWidth) x \(paper.contentHeight) pt)")
        }
        let planned = try plan(document, paper: paper)
        guard !planned.isEmpty else { throw PrintError.emptyDocument }
        var layout = PageLayout(contentHeight: paper.contentHeight, spacing: options.blockSpacing, limit: options.pageLimit)
        let isolated = try place(planned, into: &layout)
        let pages = layout.finish()
        return PrintPlan(pages: pages, report: report(planned, pages: pages, paper: paper, isolated: isolated))
    }

    /// Plans the pages for a document, suspending between units of work so other tasks can run, and stopping when cancelled.
    ///
    /// The result is identical to ``paginate(_:on:)``: the same measurements are taken in the same order and the same pages come
    /// out. What differs is that after each block is measured, each block is placed and each chunk of a split paragraph is cut,
    /// the task checks for cancellation and then yields (`Task.yield()`), so a main-actor measurer (the renderer's) lets input and
    /// animation run between blocks. A single block's measurement is never interrupted.
    ///
    /// This runs on the caller's actor (it does not hop to a background executor), so a measurer that must run on the main actor
    /// works when the call is made from the main actor.
    ///
    /// ```swift
    /// import SwiftPrintKit
    ///
    /// let paginator = Paginator(measuring: FixedPrintMeasuring())
    /// let note = PrintCallout(id: "note", text: "Quarterly figures.")
    /// let document = PrintDocument(title: "Report", sections: [PrintSection(id: "s", title: "", blocks: [.callout(note)])])
    /// let plan = try await paginator.paginate(document, on: .a4, progress: nil)
    /// print(plan.report.pageCount)
    /// ```
    ///
    /// - Parameters:
    ///   - document: What to print.
    ///   - paper: The paper, orientation and margins.
    ///   - progress: Called after each block is measured and once more when the pages are known. `nil` for none.
    /// - Returns: The pages and a report, as ``paginate(_:on:)``.
    /// - Throws: ``PrintError``, or `CancellationError` when the task is cancelled. A cancelled plan returns nothing.
    public nonisolated(nonsending) func paginate(
        _ document: PrintDocument, on paper: PaperSize, progress: (@Sendable (PrintProgress) -> Void)?
    ) async throws -> PrintPlan {
        try options.validate()
        guard paper.isUsable else {
            throw PrintError.invalidPaper("\(paper.name) leaves no content area (\(paper.contentWidth) x \(paper.contentHeight) pt)")
        }
        try await Self.checkpoint()
        let planned = try await planAsync(document, paper: paper, progress: progress)
        guard !planned.isEmpty else { throw PrintError.emptyDocument }
        var layout = PageLayout(contentHeight: paper.contentHeight, spacing: options.blockSpacing, limit: options.pageLimit)
        let isolated = try await placeAsync(planned, into: &layout)
        let pages = layout.finish()
        progress?(PrintProgress(
            phase: .planning, blocksPlanned: planned.count, blockCount: planned.count, pagesDone: pages.count, pageCount: pages.count))
        return PrintPlan(pages: pages, report: report(planned, pages: pages, paper: paper, isolated: isolated))
    }

    /// Where a long job lets others in: first the cancellation check, so a cancelled job stops without waiting for a turn, then
    /// the yield, then the check again, since the cancel usually arrives while this task is suspended.
    static func checkpoint() async throws {
        try Task.checkCancellation()
        await Task.yield()
        try Task.checkCancellation()
    }
}

// MARK: - Planning: reflow and scale, per block

/// A block after reflow and scale: its heights are final (scale applied) and it is ready to be placed.
struct PlannedBlock {
    var sectionIndex: Int
    var blockIndex: Int?
    var id: String
    var kind: String
    var scale: Double
    var visibleColumns: [Int]
    var droppedColumns: [String]
    /// The height of the repeated header, or 0 when the block has none.
    var header: Double
    var hasHeader: Bool
    /// The scaled height of each element.
    var elements: [Double]
    var startsNewPage: Bool
    /// Paragraphs too long for any page: element index to text. Their entry in `elements` is the smallest chunk (two lines);
    /// the real chunks are cut when the block is placed, because their size depends on the room left on the page.
    var splitText: [Int: String] = [:]
    /// The width the block is laid out in, for measuring the chunks.
    var layoutWidth: Double = 0
    /// The height of one line of the block's prose, unscaled; 0 when the block has no split paragraph.
    var lineHeight: Double = 0
    /// For a block inside a ``PrintGroup``: its index in the group's flattened members, and the group's identifier.
    var memberIndex: Int?
    var groupID: String?
    /// On the first non-empty member of a group: how many planned entries, from this one, belong to the group. 0 elsewhere.
    var groupSpan = 0
    /// Whether the block's last element stays with the first slice of the block after it, and how tall that slice is.
    var keepWithNext = false
    var followerMinimum: Double?
    /// For a card grid: the columns, the number of cards (`elements` are rows of cards), and whether it is drawn as a table.
    var cardColumns = 0
    var cardCount = 0
    var isTableFallback = false

    var isHeading: Bool { kind == "heading" }
    /// The height of everything in the block, unsplit: its header and every element.
    var totalHeight: Double { header + elements.reduce(0, +) }
    /// The smallest slice that may be placed: the header and the first element.
    var minimumChunk: Double { header + (elements.first ?? 0) }
    var isEmpty: Bool { elements.isEmpty && !hasHeader }
}

extension Paginator {
    private func plan(_ document: PrintDocument, paper: PaperSize) throws -> [PlannedBlock] {
        var result: [PlannedBlock] = []
        for (sectionIndex, section) in document.sections.enumerated() {
            var first = section.startsNewPage
            if !section.title.isEmpty {
                let heading = PrintBlock.heading(PrintHeading(id: "\(section.id)#title", text: section.title, level: 1))
                var planned = try planBlock(heading, paper: paper, sectionIndex: sectionIndex, blockIndex: nil)
                planned.startsNewPage = first
                first = false
                result.append(planned)
            }
            for (blockIndex, block) in section.blocks.enumerated() {
                var entries = try planEntries(block, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)
                Self.markStart(&entries, first: &first)
                result.append(contentsOf: entries)
            }
        }
        return result
    }

    /// How many planned entries a block becomes: one, or one per member of a group.
    static func entryCount(_ block: PrintBlock) -> Int {
        if case .group(let group) = block { return group.flattened.count }
        return 1
    }

    /// Marks the first non-empty entry of a block as starting a new page when its section asks for one, and a group's first
    /// non-empty entry as the start of the group.
    private static func markStart(_ entries: inout [PlannedBlock], first: inout Bool) {
        guard let index = entries.firstIndex(where: { !$0.isEmpty }) else { return }
        if first {
            entries[index].startsNewPage = true
            first = false
        }
        if entries[index].groupID != nil { entries[index].groupSpan = entries.count - index }
    }

    /// One block's planned entries: the block itself, or the members of a group, each planned on its own.
    private func planEntries(_ block: PrintBlock, paper: PaperSize, sectionIndex: Int, blockIndex: Int) throws -> [PlannedBlock] {
        guard case .group(let group) = block else {
            return [try planBlock(block, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)]
        }
        return try group.flattened.enumerated().map { member, inner in
            var planned = try planBlock(inner, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)
            planned.memberIndex = member
            planned.groupID = group.id
            return planned
        }
    }

    /// ``plan(_:paper:)`` with a checkpoint after each block, each card of a card grid and each member of a group. The per-block work
    /// is the same function.
    fileprivate nonisolated(nonsending) func planAsync(
        _ document: PrintDocument, paper: PaperSize, progress: (@Sendable (PrintProgress) -> Void)?
    ) async throws -> [PlannedBlock] {
        let total = document.sections.reduce(0) { count, section in
            count + section.blocks.reduce(section.title.isEmpty ? 0 : 1) { $0 + Self.entryCount($1) }
        }
        var result: [PlannedBlock] = []
        func finished() async throws {
            progress?(PrintProgress(phase: .planning, blocksPlanned: result.count, blockCount: total))
            try await Self.checkpoint()
        }
        for (sectionIndex, section) in document.sections.enumerated() {
            var first = section.startsNewPage
            if !section.title.isEmpty {
                let heading = PrintBlock.heading(PrintHeading(id: "\(section.id)#title", text: section.title, level: 1))
                var planned = try planBlock(heading, paper: paper, sectionIndex: sectionIndex, blockIndex: nil)
                planned.startsNewPage = first
                first = false
                result.append(planned)
                try await finished()
            }
            for (blockIndex, block) in section.blocks.enumerated() {
                var entries: [PlannedBlock] = []
                if case .group(let group) = block {
                    for (member, inner) in group.flattened.enumerated() {
                        var planned = try await planBlockAsync(inner, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)
                        planned.memberIndex = member
                        planned.groupID = group.id
                        entries.append(planned)
                        try await Self.checkpoint()
                    }
                } else {
                    entries = [try await planBlockAsync(block, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)]
                }
                Self.markStart(&entries, first: &first)
                for entry in entries {
                    result.append(entry)
                    try await finished()
                }
            }
        }
        return result
    }

    /// ``planBlock(_:paper:sectionIndex:blockIndex:)`` that suspends between the cards of a card grid.
    private nonisolated(nonsending) func planBlockAsync(
        _ block: PrintBlock, paper: PaperSize, sectionIndex: Int, blockIndex: Int?
    ) async throws -> PlannedBlock {
        guard case .cardGrid(let grid) = block else {
            return try planBlock(block, paper: paper, sectionIndex: sectionIndex, blockIndex: blockIndex)
        }
        let label = "\(block.kind) '\(block.id)'"
        let base = Self.base(for: block, sectionIndex: sectionIndex, blockIndex: blockIndex)
        let layout = cardLayout(grid, paper: paper)
        guard !layout.asTable else { return try planCardTable(grid, base: base, paper: paper, label: label) }
        let pinned = PrintBlock.cardGrid(grid.pinned(columns: layout.columns))
        var heights: [Double] = []
        for index in grid.cards.indices {
            heights.append(measuring.measure(pinned, part: .element(index), width: paper.contentWidth).height)
            try await Self.checkpoint()
        }
        return try finishCardGrid(heights, columns: layout.columns, base: base, paper: paper, label: label)
    }

    private static func base(for block: PrintBlock, sectionIndex: Int, blockIndex: Int?) -> PlannedBlock {
        PlannedBlock(
            sectionIndex: sectionIndex, blockIndex: blockIndex, id: block.id, kind: block.kind, scale: 1, visibleColumns: [],
            droppedColumns: [], header: 0, hasHeader: false, elements: [], startsNewPage: false)
    }

    private func planBlock(_ block: PrintBlock, paper: PaperSize, sectionIndex: Int, blockIndex: Int?) throws -> PlannedBlock {
        let label = "\(block.kind) '\(block.id)'"
        let base = Self.base(for: block, sectionIndex: sectionIndex, blockIndex: blockIndex)
        switch block {
        case .table(let table):
            return try planTable(table, base: base, paper: paper, label: label)
        case .heading, .callout, .masthead:
            return try planUnit(block, base: base, paper: paper, label: label, nominal: options.nominalTypeSize)
        case .paragraphs(let value):
            var planned = try planParagraphs(value, block: block, base: base, paper: paper, label: label)
            planned.keepWithNext = value.keepWithNext
            return planned
        case .keyValues(let value):
            var planned = try planFlow(block, count: value.pairs.count, base: base, paper: paper, label: label)
            planned.keepWithNext = value.keepWithNext
            return planned
        case .fixedPage(let page):
            return try planFixedPage(page, block: block, base: base, paper: paper, label: label)
        case .cardGrid(let grid):
            return try planCardGrid(grid, base: base, paper: paper, label: label)
        case .group:
            // A group is expanded into its members before any is planned; a lone group block here has nothing of its own.
            return base
        }
    }

    // MARK: Card grids

    /// How a card grid lays out on a paper: its column count, and whether it falls back to a table.
    private func cardLayout(_ grid: PrintCardGrid, paper: PaperSize) -> (columns: Int, asTable: Bool) {
        let columns = grid.columnCount(contentWidth: paper.contentWidth, paperClass: paper.paperClass)
        return (columns, columns == 1 && grid.narrowFallback == .table)
    }

    private func planCardTable(_ grid: PrintCardGrid, base: PlannedBlock, paper: PaperSize, label: String) throws -> PlannedBlock {
        var planned = try planTable(grid.asTable(), base: base, paper: paper, label: label)
        planned.isTableFallback = true
        return planned
    }

    private func planCardGrid(_ grid: PrintCardGrid, base: PlannedBlock, paper: PaperSize, label: String) throws -> PlannedBlock {
        let layout = cardLayout(grid, paper: paper)
        guard !layout.asTable else { return try planCardTable(grid, base: base, paper: paper, label: label) }
        let pinned = PrintBlock.cardGrid(grid.pinned(columns: layout.columns))
        let heights = grid.cards.indices.map { measuring.measure(pinned, part: .element($0), width: paper.contentWidth).height }
        return try finishCardGrid(heights, columns: layout.columns, base: base, paper: paper, label: label)
    }

    /// Rows of cards from the cards' heights: a row is its tallest card; a row taller than a page scales within the floor, else the
    /// grid cannot fit. A card is never split.
    private func finishCardGrid(
        _ heights: [Double], columns: Int, base: PlannedBlock, paper: PaperSize, label: String
    ) throws -> PlannedBlock {
        var planned = base
        guard !heights.isEmpty else { return planned }
        var rows: [Double] = []
        var start = 0
        while start < heights.count {
            let end = min(start + columns, heights.count)
            rows.append(heights[start..<end].max() ?? 0)
            start = end
        }
        let scale = min(1, heightRatio(rows.max() ?? 0, in: paper.contentHeight))
        let floor = try options.floorScale(nominal: options.nominalTypeSize)
        guard scale >= floor - Self.epsilon else { throw PrintError.cannotFit(block: label, minimumScale: scale) }
        planned.scale = scale
        planned.elements = rows.map { $0 * scale }
        planned.cardColumns = columns
        planned.cardCount = heights.count
        return planned
    }

    /// The scale that fits a width into the content width, never above 1.
    private func widthRatio(_ width: Double, in available: Double) -> Double {
        guard width > available + Self.widthTolerance, width > 0 else { return 1 }
        return available / width
    }

    /// The scale that fits a height into the content height, never above 1.
    private func heightRatio(_ height: Double, in available: Double) -> Double {
        guard height > available, height > 0 else { return 1 }
        return available / height
    }

    private func planTable(_ table: PrintTable, base: PlannedBlock, paper: PaperSize, label: String) throws -> PlannedBlock {
        guard !table.columns.isEmpty else { throw PrintError.malformedTable(block: table.id, row: 0) }
        for (index, row) in table.rows.enumerated() where row.count != table.columns.count {
            throw PrintError.malformedTable(block: table.id, row: index)
        }
        // 1. Reflow: drop the lowest-priority droppable column until the table fits the width.
        var visible = Array(table.columns.indices)
        var dropped: [String] = []
        var reduced = Self.reduce(table, to: visible)
        var size = measuring.measure(.table(reduced), part: .whole, width: paper.contentWidth)
        while size.width > paper.contentWidth + Self.widthTolerance, let victim = Self.nextDrop(in: visible, of: table) {
            visible.removeAll { $0 == victim }
            dropped.append(table.columns[victim].title)
            reduced = Self.reduce(table, to: visible)
            size = measuring.measure(.table(reduced), part: .whole, width: paper.contentWidth)
        }
        // 2. Scale: only what reflow could not solve. A table never scales to fit a page's *length*; that is what splitting
        // is for. A row taller than a page is the exception, since a row cannot be split.
        let headerHeight = measuring.measure(.table(reduced), part: .header, width: paper.contentWidth).height
        let rowHeights = reduced.rows.indices.map {
            measuring.measure(.table(reduced), part: .element($0), width: paper.contentWidth).height
        }
        let tallest = headerHeight + (rowHeights.max() ?? 0)
        let scale = min(1, widthRatio(size.width, in: paper.contentWidth), heightRatio(tallest, in: paper.contentHeight))
        let floor = try options.floorScale(nominal: options.nominalTypeSize)
        guard scale >= floor - Self.epsilon else {
            throw PrintError.cannotFit(block: label, minimumScale: scale)
        }
        var planned = base
        planned.scale = scale
        planned.visibleColumns = visible
        planned.droppedColumns = dropped
        planned.header = headerHeight * scale
        planned.hasHeader = true
        planned.elements = rowHeights.map { $0 * scale }
        return planned
    }

    static func reduce(_ table: PrintTable, to visible: [Int]) -> PrintTable {
        var styles: [PrintCellAddress: PrintCellStyle] = [:]
        if !table.cellStyles.isEmpty {
            let positions = Dictionary(visible.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            for (address, style) in table.cellStyles {
                if let position = positions[address.column] { styles[PrintCellAddress(row: address.row, column: position)] = style }
            }
        }
        return PrintTable(
            id: table.id, columns: visible.map { table.columns[$0] },
            rows: table.rows.map { row in visible.map { row[$0] } }, cellStyles: styles)
    }

    /// The droppable visible column with the lowest priority; the rightmost among equals. `nil` when only required columns
    /// remain.
    static func nextDrop(in visible: [Int], of table: PrintTable) -> Int? {
        var best: Int?
        for index in visible where table.columns[index].priority != .required {
            guard let current = best else {
                best = index
                continue
            }
            if table.columns[index].priority <= table.columns[current].priority { best = index }
        }
        return best
    }

    /// A block that is never split: scale it uniformly to fit the page, within the floor.
    private func planUnit(
        _ block: PrintBlock, base: PlannedBlock, paper: PaperSize, label: String, nominal: Double
    ) throws -> PlannedBlock {
        let size = measuring.measure(block, part: .whole, width: paper.contentWidth)
        let scale = min(1, widthRatio(size.width, in: paper.contentWidth), heightRatio(size.height, in: paper.contentHeight))
        let floor = try options.floorScale(nominal: nominal)
        guard scale >= floor - Self.epsilon else {
            throw PrintError.cannotFit(block: label, minimumScale: scale)
        }
        var planned = base
        planned.scale = scale
        planned.elements = [size.height * scale]
        return planned
    }

    /// Prose or key-value pairs: elements flow between pages; one element taller than a page scales within the floor.
    private func planFlow(_ block: PrintBlock, count: Int, base: PlannedBlock, paper: PaperSize, label: String) throws -> PlannedBlock {
        guard count > 0 else { return base }
        let whole = measuring.measure(block, part: .whole, width: paper.contentWidth)
        let heights = (0..<count).map { measuring.measure(block, part: .element($0), width: paper.contentWidth).height }
        let scale = min(1, widthRatio(whole.width, in: paper.contentWidth), heightRatio(heights.max() ?? 0, in: paper.contentHeight))
        let floor = try options.floorScale(nominal: options.nominalTypeSize)
        guard scale >= floor - Self.epsilon else {
            throw PrintError.cannotFit(block: label, minimumScale: scale)
        }
        var planned = base
        planned.scale = scale
        planned.elements = heights.map { $0 * scale }
        return planned
    }

    /// Prose. Paragraphs flow between pages like any flow block; a paragraph too tall for a page even at the floor scale is not
    /// refused but marked to be split into chunks when it is placed.
    private func planParagraphs(
        _ value: PrintParagraphs, block: PrintBlock, base: PlannedBlock, paper: PaperSize, label: String
    ) throws -> PlannedBlock {
        let count = value.paragraphs.count
        guard count > 0 else { return base }
        let floor = try options.floorScale(nominal: options.nominalTypeSize)
        let whole = measuring.measure(block, part: .whole, width: paper.contentWidth)
        let heights = (0..<count).map { measuring.measure(block, part: .element($0), width: paper.contentWidth).height }
        let widthScale = widthRatio(whole.width, in: paper.contentWidth)
        let tooTall = heights.indices.filter {
            min(widthScale, heightRatio(heights[$0], in: paper.contentHeight)) < floor - Self.epsilon
        }
        guard !tooTall.isEmpty else {
            return try planFlow(block, count: count, base: base, paper: paper, label: label)
        }
        // A paragraph is split, not shrunk, so the width must still fit at the floor, and one line (and the marker that
        // heads a later chunk) must fit a page.
        guard widthScale >= floor - Self.epsilon else { throw PrintError.cannotFit(block: label, minimumScale: widthScale) }
        let line = measuring.measure(Self.probe(for: value.id, text: "x"), part: .element(0), width: paper.contentWidth).height
        let needed = line + options.continuationMarkerHeight
        guard line > 0, needed <= paper.contentHeight + Self.epsilon else {
            throw PrintError.cannotFit(block: label, minimumScale: paper.contentHeight / max(needed, Self.epsilon))
        }
        let rest = heights.indices.filter { !tooTall.contains($0) }.map { heights[$0] }
        let scale = min(widthScale, heightRatio(rest.max() ?? 0, in: paper.contentHeight))
        guard scale >= floor - Self.epsilon else { throw PrintError.cannotFit(block: label, minimumScale: scale) }
        var planned = base
        planned.scale = scale
        planned.layoutWidth = paper.contentWidth
        planned.lineHeight = line
        planned.elements = heights.indices.map { index in
            tooTall.contains(index) ? min(2 * line, paper.contentHeight / scale) * scale : heights[index] * scale
        }
        for index in tooTall { planned.splitText[index] = value.paragraphs[index] }
        return planned
    }

    /// A one-paragraph block, for measuring a piece of a paragraph.
    static func probe(for id: String, text: String) -> PrintBlock {
        .paragraphs(PrintParagraphs(id: "\(id)#chunk", paragraphs: [text]))
    }

    private func planFixedPage(
        _ page: PrintFixedPage, block: PrintBlock, base: PlannedBlock, paper: PaperSize, label: String
    ) throws -> PlannedBlock {
        let nominal = page.nominalTypeSize ?? options.nominalTypeSize
        let floor = try options.floorScale(nominal: nominal)
        let whole = measuring.measure(block, part: .whole, width: paper.contentWidth)
        let wholeScale = min(1, widthRatio(whole.width, in: paper.contentWidth), heightRatio(whole.height, in: paper.contentHeight))
        switch page.split {
        case .never:
            guard wholeScale >= floor - Self.epsilon else { throw PrintError.cannotFit(block: label, minimumScale: wholeScale) }
            var planned = base
            planned.scale = wholeScale
            planned.elements = [whole.height * wholeScale]
            return planned
        case .segments(let count):
            guard count > 0 else { throw PrintError.invalidSplit(block: page.id) }
            if wholeScale >= floor - Self.epsilon {
                var planned = base
                planned.scale = wholeScale
                planned.elements = [whole.height * wholeScale]
                return planned
            }
            // Too big to scale to one page within the floor: flow it along its segments, at the width scale.
            let scale = min(1, widthRatio(whole.width, in: paper.contentWidth))
            let heights = (0..<count).map { measuring.measure(block, part: .element($0), width: paper.contentWidth).height }
            let needed = min(scale, heightRatio(heights.max() ?? 0, in: paper.contentHeight))
            guard needed >= floor - Self.epsilon else { throw PrintError.cannotFit(block: label, minimumScale: needed) }
            var planned = base
            planned.scale = scale
            planned.elements = heights.map { $0 * scale }
            return planned
        }
    }

    /// Tolerance for comparing scales and heights computed by division.
    static let epsilon = 1e-9

    /// How far a measured width may exceed the content width and still count as fitting, in points: a hundredth of a point
    /// (about 0.0035 mm, far below anything a printer resolves).
    ///
    /// A measurer that stretches columns to the content width returns a width that differs from it only by floating point
    /// rounding (on the order of 1e-13 at page sizes), and a comparison without a tolerance read that as an overflow and
    /// dropped a column that fit. The tolerance is absolute, not relative: it is orders of magnitude above rounding at any
    /// paper a document will meet, and orders below the half point at which a table really is wider than its page.
    static let widthTolerance = 0.01
}

// MARK: - Placement: paginate

/// The pages being built.
struct PageLayout {
    let contentHeight: Double
    let spacing: Double
    let limit: Int
    private(set) var pages: [PrintPage] = []
    private var current: [PrintPlacement] = []
    private var used: Double = 0

    init(contentHeight: Double, spacing: Double, limit: Int) {
        self.contentHeight = contentHeight
        self.spacing = spacing
        self.limit = limit
    }

    var isEmpty: Bool { current.isEmpty }

    /// The height a new placement could occupy on the current page, spacing included.
    var available: Double { current.isEmpty ? contentHeight : contentHeight - used - spacing }

    /// Closes the current page, if it has anything on it.
    mutating func newPage() {
        guard !current.isEmpty else { return }
        pages.append(PrintPage(number: pages.count + 1, placements: current, usedHeight: used))
        current = []
        used = 0
    }

    /// Adds a placement to the current page, opening it (and enforcing the ceiling) if it is the first.
    mutating func add(_ placement: PrintPlacement) throws {
        if current.isEmpty, pages.count >= limit { throw PrintError.tooManyPages(limit: limit) }
        var placed = placement
        placed.y = current.isEmpty ? 0 : used + spacing
        used = placed.y + placed.height
        current.append(placed)
    }

    mutating func finish() -> [PrintPage] {
        newPage()
        return pages
    }
}

extension Paginator {
    /// Places every block. Returns the indices of headings that had to sit alone on a page.
    private func place(_ planned: [PlannedBlock], into layout: inout PageLayout) throws -> Set<Int> {
        var isolated = Set<Int>()
        var breakBeforeNext = false
        for (index, block) in planned.enumerated() {
            if block.isEmpty { continue }
            try prepare(index, of: planned, layout: &layout, isolated: &isolated, breakBeforeNext: &breakBeforeNext)
            try placeFlow(Self.withFollower(block, at: index, of: planned), into: &layout)
        }
        return isolated
    }

    /// ``place(_:into:)`` with a checkpoint after each block, and between the chunks of a split paragraph.
    fileprivate nonisolated(nonsending) func placeAsync(_ planned: [PlannedBlock], into layout: inout PageLayout) async throws -> Set<Int> {
        var isolated = Set<Int>()
        var breakBeforeNext = false
        for (index, block) in planned.enumerated() {
            if block.isEmpty { continue }
            try prepare(index, of: planned, layout: &layout, isolated: &isolated, breakBeforeNext: &breakBeforeNext)
            try await placeFlowAsync(Self.withFollower(block, at: index, of: planned), into: &layout)
            try await Self.checkpoint()
        }
        return isolated
    }

    /// What happens before a block is placed: a section's fresh page, the room a group needs, the room a heading needs.
    private func prepare(
        _ index: Int, of planned: [PlannedBlock], layout: inout PageLayout, isolated: inout Set<Int>, breakBeforeNext: inout Bool
    ) throws {
        let block = planned[index]
        if block.startsNewPage { layout.newPage() }
        if block.groupSpan > 0, keepGroupTogether(at: index, of: planned, layout: &layout) {
            // The group's room is made; a page break owed by a heading just before it has been taken.
            breakBeforeNext = false
        }
        if block.isHeading {
            if try keepHeadingWithNext(at: index, of: planned, layout: &layout) {
                isolated.insert(index)
                breakBeforeNext = true
            }
        } else if breakBeforeNext {
            layout.newPage()
            breakBeforeNext = false
        }
    }

    /// The height a group needs on one page, or `nil` when it cannot be kept whole: it is taller than a page, or a member is a
    /// paragraph that must itself be split.
    private func groupKeepHeight(at index: Int, of planned: [PlannedBlock], contentHeight: Double, spacing: Double) -> Double? {
        let members = planned[index..<min(planned.count, index + planned[index].groupSpan)].filter { !$0.isEmpty }
        guard !members.isEmpty, members.allSatisfy({ $0.splitText.isEmpty }) else { return nil }
        let total = members.reduce(0.0) { $0 + $1.totalHeight } + spacing * Double(members.count - 1)
        return total <= contentHeight + Self.epsilon ? total : nil
    }

    /// Starts a fresh page when a group that fits a page does not fit the room left. Returns whether the group is kept whole.
    private func keepGroupTogether(at index: Int, of planned: [PlannedBlock], layout: inout PageLayout) -> Bool {
        guard let total = groupKeepHeight(at: index, of: planned, contentHeight: layout.contentHeight, spacing: layout.spacing) else {
            return false
        }
        if total > layout.available + Self.epsilon { layout.newPage() }
        return true
    }

    /// The block with the height of the first slice of the block after it, when it is to be kept with that one.
    private static func withFollower(_ block: PlannedBlock, at index: Int, of planned: [PlannedBlock]) -> PlannedBlock {
        guard block.keepWithNext, block.splitText.isEmpty else { return block }
        var copy = block
        var cursor = index + 1
        while cursor < planned.count, planned[cursor].isEmpty { cursor += 1 }
        if cursor < planned.count, !planned[cursor].startsNewPage { copy.followerMinimum = planned[cursor].minimumChunk }
        return copy
    }

    /// Makes room for a run of headings and the first piece of whatever follows them, or starts a fresh page.
    ///
    /// - Returns: `true` when the headings and the next block cannot share any page, so the headings are placed alone and
    ///   the block must start the following page. Throws only when the headings themselves exceed a page.
    private func keepHeadingWithNext(at index: Int, of planned: [PlannedBlock], layout: inout PageLayout) throws -> Bool {
        var need = 0.0
        var cursor = index
        // The run of headings starting here, then the first non-empty block after them. A group after the run makes its own room.
        while cursor < planned.count, planned[cursor].isHeading || planned[cursor].isEmpty {
            if cursor > index, planned[cursor].groupSpan > 0 { break }
            if !planned[cursor].isEmpty { need += (need > 0 ? layout.spacing : 0) + planned[cursor].minimumChunk }
            cursor += 1
        }
        let headingsOnly = need
        if cursor < planned.count, !planned[cursor].startsNewPage {
            var follower = planned[cursor].minimumChunk
            if cursor > index, planned[cursor].groupSpan > 0,
                let whole = groupKeepHeight(at: cursor, of: planned, contentHeight: layout.contentHeight, spacing: layout.spacing)
            {
                follower = whole
            }
            need += layout.spacing + follower
        }
        if need > layout.contentHeight + Self.epsilon {
            // The block needs a page of its own. The headings may stand alone, but only if they fit a page themselves.
            if headingsOnly > layout.contentHeight + Self.epsilon {
                let required = layout.contentHeight / headingsOnly
                throw PrintError.cannotFit(block: "heading '\(planned[index].id)'", minimumScale: required)
            }
            if headingsOnly > layout.available + Self.epsilon { layout.newPage() }
            return true
        }
        if need > layout.available + Self.epsilon { layout.newPage() }
        return false
    }

    /// Where placing a block has got to.
    fileprivate struct FlowCursor {
        var next = 0
        var continuation = false
    }

    /// What one step of placing a block asks the driver to do next.
    fileprivate enum FlowStep {
        /// Nothing special: the cursor moved (or a page was started) and the driver checks whether elements remain.
        case more
        /// The element at the cursor is a paragraph too long for a page: cut it into chunks, then call ``finishSplit(_:)``.
        case splitParagraph(text: String, element: Int, continuation: Bool)
    }

    /// Places one block, slice by slice, starting a new page whenever nothing more fits.
    private func placeFlow(_ block: PlannedBlock, into layout: inout PageLayout) throws {
        var cursor = FlowCursor()
        repeat {
            if case .splitParagraph(let text, let element, let continuation) = try placeFlowStep(block, cursor: &cursor, layout: &layout) {
                try placeChunks(of: text, element: element, in: block, continuation: continuation, layout: &layout)
                Self.finishSplit(&cursor)
            }
        } while cursor.next < block.elements.count
    }

    /// ``placeFlow(_:into:)`` that checkpoints between the chunks of a split paragraph.
    fileprivate nonisolated(nonsending) func placeFlowAsync(_ block: PlannedBlock, into layout: inout PageLayout) async throws {
        var cursor = FlowCursor()
        repeat {
            if case .splitParagraph(let text, let element, let continuation) = try placeFlowStep(block, cursor: &cursor, layout: &layout) {
                let chunker = makeChunker(text: text, block: block)
                var start = 0
                while start < chunker.count {
                    try placeChunk(chunker, start: &start, element: element, in: block, continuation: continuation, layout: &layout)
                    try await Self.checkpoint()
                }
                Self.finishSplit(&cursor)
            }
        } while cursor.next < block.elements.count
    }

    fileprivate static func finishSplit(_ cursor: inout FlowCursor) {
        cursor.next += 1
        cursor.continuation = true
    }

    /// One pass of the placement loop for a block: places the slice that fits, or starts a page, or reports a split paragraph.
    private func placeFlowStep(_ block: PlannedBlock, cursor: inout FlowCursor, layout: inout PageLayout) throws -> FlowStep {
        let next = cursor.next
        let available = layout.available
        var height = block.header
        var count = 0
        while next + count < block.elements.count, block.splitText[next + count] == nil,
            height + block.elements[next + count] <= available + Self.epsilon
        {
            height += block.elements[next + count]
            count += 1
        }
        if let follower = block.followerMinimum, count > 0, next + count == block.elements.count, !layout.isEmpty,
            height + layout.spacing + follower > available + Self.epsilon,
            block.elements[next + count - 1] + layout.spacing + follower <= layout.contentHeight + Self.epsilon
        {
            // The last element would end this page without the block that follows it, and the two fit a page together: leave the
            // last element for the next page. When the pair fits no page, nothing is gained by moving, and the blocks flow as they are.
            count -= 1
            height -= block.elements[next + count]
            if count == 0 {
                layout.newPage()
                return .more
            }
        }
        let headerOnly = block.elements.isEmpty && block.hasHeader && block.header <= available + Self.epsilon
        if count == 0, let text = block.splitText[next] {
            return .splitParagraph(text: text, element: next, continuation: cursor.continuation)
        }
        if count == 0, !headerOnly, !block.elements.isEmpty {
            guard !layout.isEmpty else {
                throw PrintError.cannotFit(block: "\(block.kind) '\(block.id)'", minimumScale: layout.contentHeight / max(block.minimumChunk, Self.epsilon))
            }
            layout.newPage()
            return .more
        }
        if block.elements.isEmpty, !headerOnly {
            // A table with no rows whose header does not fit in the rest of this page.
            guard !layout.isEmpty else {
                throw PrintError.cannotFit(block: "\(block.kind) '\(block.id)'", minimumScale: layout.contentHeight / max(block.header, Self.epsilon))
            }
            layout.newPage()
            return .more
        }
        return try placeSlice(block, cursor: &cursor, layout: &layout, count: count, height: height)
    }

    /// Adds the slice of `count` elements at the cursor to the page.
    private func placeSlice(
        _ block: PlannedBlock, cursor: inout FlowCursor, layout: inout PageLayout, count: Int, height: Double
    ) throws -> FlowStep {
        let next = cursor.next
        // A card grid's elements are rows of cards; a placement names the cards.
        var elements = next..<(next + count)
        if block.cardColumns > 0 {
            elements = (next * block.cardColumns)..<min((next + count) * block.cardColumns, block.cardCount)
        }
        try layout.add(PrintPlacement(
            sectionIndex: block.sectionIndex, blockIndex: block.blockIndex, memberIndex: block.memberIndex, blockID: block.id,
            kind: block.kind, elements: elements, includesHeader: block.hasHeader, isContinuation: cursor.continuation,
            scale: block.scale, visibleColumns: block.visibleColumns, y: 0, height: height, cardColumns: block.cardColumns,
            isTableFallback: block.isTableFallback))
        cursor.next += count
        cursor.continuation = true
        return .more
    }

    private func makeChunker(text: String, block: PlannedBlock) -> ParagraphChunker {
        let width = block.layoutWidth
        let id = block.id
        let measuring = self.measuring
        return ParagraphChunker(text: text, minimumHeight: 2 * block.lineHeight) { piece in
            measuring.measure(Self.probe(for: id, text: piece), part: .element(0), width: width).height
        }
    }

    /// Places one paragraph that is too long for a page, chunk by chunk: each chunk takes what the current page has left, and a
    /// chunk that is not the last ends its page.
    private func placeChunks(
        of text: String, element: Int, in block: PlannedBlock, continuation: Bool, layout: inout PageLayout
    ) throws {
        let chunker = makeChunker(text: text, block: block)
        var start = 0
        while start < chunker.count {
            try placeChunk(chunker, start: &start, element: element, in: block, continuation: continuation, layout: &layout)
        }
    }

    /// One step of cutting a paragraph: places the next chunk (advancing `start`), or starts a new page when none fits.
    private func placeChunk(
        _ chunker: ParagraphChunker, start: inout Int, element: Int, in block: PlannedBlock, continuation: Bool,
        layout: inout PageLayout
    ) throws {
        let marker = start > 0 ? options.continuationMarkerHeight : 0
        let budget = (layout.available - marker) / block.scale
        guard let chunk = chunker.chunk(from: start, budget: budget, allowShort: layout.isEmpty) else {
            guard !layout.isEmpty else {
                throw PrintError.cannotFit(
                    block: "\(block.kind) '\(block.id)'",
                    minimumScale: layout.contentHeight / max(block.lineHeight + marker, Self.epsilon))
            }
            layout.newPage()
            return
        }
        let height = chunker.height(start, chunk.end) * block.scale + marker
        try layout.add(PrintPlacement(
            sectionIndex: block.sectionIndex, blockIndex: block.blockIndex, memberIndex: block.memberIndex, blockID: block.id,
            kind: block.kind, elements: element..<(element + 1), includesHeader: false, isContinuation: continuation || start > 0,
            scale: block.scale, visibleColumns: [], y: 0, height: height, textRange: start..<chunk.end,
            continuationMarkerHeight: marker, endsMidWord: chunk.endsMidWord))
        start = chunk.end
        if start < chunker.count { layout.newPage() }
    }

    fileprivate func report(
        _ planned: [PlannedBlock], pages: [PrintPage], paper: PaperSize, isolated: Set<Int>
    ) -> PrintReport {
        let blocks = planned.enumerated().map { index, block -> BlockReport in
            func isBlock(_ placement: PrintPlacement) -> Bool {
                placement.sectionIndex == block.sectionIndex && placement.blockIndex == block.blockIndex
                    && placement.memberIndex == block.memberIndex
            }
            let numbers = pages.filter { page in page.placements.contains(where: isBlock) }.map(\.number)
            let pieces = pages.flatMap(\.placements).filter { isBlock($0) && $0.textRange != nil }
            return BlockReport(
                blockID: block.id, kind: block.kind, scale: block.scale, droppedColumns: block.droppedColumns, pages: numbers,
                isolatedHeading: isolated.contains(index), splitParagraphCount: Set(pieces.flatMap { $0.elements }).count,
                hardBrokenWordCount: pieces.filter(\.endsMidWord).count, cardColumns: block.cardColumns,
                usedTableFallback: block.isTableFallback, groupID: block.groupID)
        }
        return PrintReport(paper: paper, pageCount: pages.count, blocks: blocks)
    }
}
