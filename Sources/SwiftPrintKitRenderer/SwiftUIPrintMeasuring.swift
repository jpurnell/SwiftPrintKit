#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

/// Records what each child of `SizeProbe` asked for.
@MainActor
final class SizeRecorder {
    var sizes: [CGSize] = []
}

/// A layout that asks every child for its size at one proposal and records the answers. It draws nothing.
///
/// This is the "custom Layout probe" the renderer spike measured against `ImageRenderer`'s render closure: the two agree on
/// every platform tried, and a hosting view's `sizeThatFits` does not (it is wrong for tables on iOS and visionOS), so a
/// hosting view is never used here.
struct SizeProbe: Layout {
    /// The proposed width, or `nil` for the ideal (unspecified) size.
    let width: Double?
    let recorder: SizeRecorder

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let asked = ProposedViewSize(width: width.map { CGFloat($0) }, height: nil)
        let answers = subviews.map { $0.sizeThatFits(asked) }
        MainActor.assumeIsolated { recorder.sizes = answers }
        return CGSize(width: answers.map(\.width).max() ?? 0, height: answers.map(\.height).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: .unspecified) }
    }
}

/// The geometry of one table at one content width, shared by measuring and drawing so they cannot disagree.
struct TableGeometry {
    /// The column widths the table is drawn at: its natural widths, or those stretched to fill the content width.
    var columnWidths: [Double]
    /// The table's width, which is the sum of the column widths.
    var width: Double
    var headerHeight: Double
    var rowHeights: [Double]
}

private struct TableKey: Hashable {
    var id: String
    var titles: [String]
    var rowCount: Int
    var width: Double
}

/// One column of one table: the widest of its cells on one line does not depend on which other columns are shown.
private struct ColumnKey: Hashable {
    var id: String
    var rowCount: Int
    var title: String
}

private struct CardKey: Hashable {
    var id: String
    var count: Int
    var columns: Int
    var width: Double
}

private struct ListKey: Hashable {
    var id: String
    var count: Int
    var width: Double
    /// The text of a single-paragraph block, so two pieces of one paragraph (the chunks of a split paragraph are measured under
    /// one identifier) never share an entry; empty for every other block, which an identifier already names.
    var content: String = ""
}

/// A `PrintMeasuring` that asks SwiftUI how big each block is.
///
/// A block is measured by laying out the same view that will draw it, offscreen, with `ImageRenderer` (the render closure's
/// size, or a `Layout` probe that records each child's size at the proposed width). A hosting view is never used: its
/// `sizeThatFits` was measured wrong for tables on iOS and visionOS.
///
/// The measurer is main-actor bound because `ImageRenderer` is. ``measure(_:part:width:)`` is nonisolated to satisfy
/// `PrintMeasuring` and asserts it runs on the main actor, so call `paginate`
/// from the main actor with a measurer made there. ``PDFExporter`` does exactly that.
///
/// A measurer caches what it measures for the lifetime of the object. Make a new one per document.
///
/// ```swift
/// import SwiftPrintKit
/// import SwiftPrintKitRenderer
///
/// @MainActor func plan() throws -> PrintPlan {
///     let note = PrintCallout(id: "note", text: "Quarterly figures.")
///     let document = PrintDocument(
///         title: "Report", sections: [PrintSection(id: "s", title: "Summary", blocks: [.callout(note)])])
///     return try Paginator(measuring: SwiftUIPrintMeasuring()).paginate(document, on: PaperSize.a4.landscape())
/// }
/// ```
@MainActor
public final class SwiftUIPrintMeasuring: PrintMeasuring {
    /// The style the blocks are laid out with.
    public let style: PrintStyle

    private var naturalWidths: [TableKey: [Double]] = [:]
    private var columnIdeals: [ColumnKey: Double] = [:]
    private var tables: [TableKey: TableGeometry] = [:]
    private var lists: [ListKey: [Double]] = [:]
    private var keyWidths: [ListKey: Double] = [:]
    private var fixed: [String: [CGSize]] = [:]
    private var cards: [CardKey: [Double]] = [:]
    private var mastheads: [String: Double] = [:]

    /// Creates a measurer.
    ///
    /// - Parameter style: The style the document will be drawn in. Measuring and drawing must use the same style.
    public init(style: PrintStyle = .standard) {
        self.style = style
    }

    /// The size of a part of a block laid out in `width` points. See `PrintMeasuring`.
    ///
    /// - Precondition: Called on the main actor. Off it, the call stops the process rather than return a wrong size.
    nonisolated public func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        MainActor.assumeIsolated { size(of: block, part: part, width: width) }
    }

    // MARK: Probing

    /// Each view's size at `width` (or its ideal size when `nil`), measured in one layout pass.
    func sizes(of views: [AnyView], width: Double?) -> [CGSize] {
        guard !views.isEmpty else { return [] }
        let recorder = SizeRecorder()
        let probe = SizeProbe(width: width, recorder: recorder) {
            ForEach(views.indices, id: \.self) { views[$0] }
        }
        let renderer = ImageRenderer(content: probe)
        renderer.render { _, _ in }
        return recorder.sizes
    }

    /// One view's size by the render closure: the way the spike measured, and the one a fixed page uses for its whole.
    func renderedSize(of view: some View) -> CGSize {
        let renderer = ImageRenderer(content: view)
        var measured = CGSize.zero
        renderer.render { size, _ in measured = size }
        return measured
    }

    // MARK: Measuring

    private func size(of block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        guard width.isFinite, width > 0 else { return PrintSize(width: 0, height: 0) }
        switch block {
        case .heading(let heading):
            let views = [AnyView(HeadingBlockView(heading: heading, style: style, width: width))]
            return PrintSize(width: width, height: sizes(of: views, width: width).first.map { Double($0.height) } ?? 0)
        case .callout(let callout):
            let views = [AnyView(CalloutBlockView(callout: callout, style: style, width: width))]
            return PrintSize(width: width, height: sizes(of: views, width: width).first.map { Double($0.height) } ?? 0)
        case .paragraphs(let value):
            return measureList(
                ListKey(
                    id: value.id, count: value.paragraphs.count, width: width,
                    content: value.paragraphs.count == 1 ? value.paragraphs[0] : ""),
                part: part, width: width
            ) {
                value.paragraphs.map { AnyView(ParagraphBlockView(text: $0, style: style, width: width)) }
            }
        case .keyValues(let value):
            let keyWidth = keyColumnWidth(value, width: width)
            return measureList(ListKey(id: value.id, count: value.pairs.count, width: width), part: part, width: width) {
                value.pairs.map { AnyView(KeyValueBlockView(pair: $0, style: style, keyWidth: keyWidth, width: width)) }
            }
        case .table(let table):
            let geometry = tableGeometry(table, contentWidth: width)
            switch part {
            case .header:
                return PrintSize(width: geometry.width, height: geometry.headerHeight)
            case .element(let index):
                let height = geometry.rowHeights.indices.contains(index) ? geometry.rowHeights[index] : 0
                return PrintSize(width: geometry.width, height: height)
            case .whole:
                return PrintSize(width: geometry.width, height: geometry.headerHeight + geometry.rowHeights.reduce(0, +))
            }
        case .fixedPage(let page):
            return measureFixedPage(page, part: part)
        case .cardGrid(let grid):
            return measureCards(grid, part: part, width: width)
        case .masthead(let masthead):
            let key = "\(masthead.id)|\(width)"
            if let cached = mastheads[key] { return PrintSize(width: width, height: cached) }
            let views = [AnyView(MastheadView(masthead: masthead, style: style, width: width))]
            let height = sizes(of: views, width: width).first.map { Double($0.height) } ?? 0
            mastheads[key] = height
            return PrintSize(width: width, height: height)
        case .group:
            // A group is never measured as one: its members are.
            return PrintSize(width: 0, height: 0)
        }
    }

    // MARK: Cards

    /// The height of every card of a grid laid out in `columns` columns across `width`, each at the card's width. Shared by measuring
    /// and drawing, so a row is drawn as tall as the paginator was told.
    func cardHeights(_ grid: PrintCardGrid, columns: Int, width: Double) -> [Double] {
        let key = CardKey(id: grid.id, count: grid.cards.count, columns: columns, width: width)
        if let cached = cards[key] { return cached }
        let cardWidth = grid.cardWidth(contentWidth: width, columns: columns)
        let views = grid.cards.map { AnyView(CardView(card: $0, style: style, width: cardWidth)) }
        let heights = sizes(of: views, width: cardWidth).map { Double($0.height) }
        cards[key] = heights
        return heights
    }

    private func measureCards(_ grid: PrintCardGrid, part: BlockPart, width: Double) -> PrintSize {
        let columns = max(1, grid.pinnedColumns ?? 1)
        let heights = cardHeights(grid, columns: columns, width: width)
        let cardWidth = grid.cardWidth(contentWidth: width, columns: columns)
        switch part {
        case .header:
            return PrintSize(width: width, height: 0)
        case .element(let index):
            return PrintSize(width: cardWidth, height: heights.indices.contains(index) ? heights[index] : 0)
        case .whole:
            var total = 0.0
            var start = 0
            while start < heights.count {
                let end = min(start + columns, heights.count)
                total += heights[start..<end].max() ?? 0
                start = end
            }
            return PrintSize(width: width, height: total)
        }
    }

    private func measureList(_ key: ListKey, part: BlockPart, width: Double, views: () -> [AnyView]) -> PrintSize {
        let heights: [Double]
        if let cached = lists[key] {
            heights = cached
        } else {
            heights = sizes(of: views(), width: width).map { Double($0.height) }
            lists[key] = heights
        }
        switch part {
        case .header:
            return PrintSize(width: width, height: 0)
        case .element(let index):
            return PrintSize(width: width, height: heights.indices.contains(index) ? heights[index] : 0)
        case .whole:
            return PrintSize(width: width, height: heights.reduce(0, +))
        }
    }

    /// The width of the key column shared by every pair of a block: the widest key, but never more than the style's fraction
    /// of the width.
    func keyColumnWidth(_ block: PrintKeyValues, width: Double) -> Double {
        let key = ListKey(id: block.id, count: block.pairs.count, width: width)
        if let cached = keyWidths[key] { return cached }
        let views = block.pairs.map { pair in
            AnyView(LabelText(text: pair.key.isEmpty ? " " : pair.key, style: style).fixedSize())
        }
        let widest = sizes(of: views, width: nil).map { Double($0.width) }.max() ?? 0
        let allowed = width * style.keyColumnFraction
        guard !allowed.isNaN else { return 24 }
        let result = min(max(widest, 24), max(24, allowed))
        keyWidths[key] = result
        return result
    }

    private func measureFixedPage(_ page: PrintFixedPage, part: BlockPart) -> PrintSize {
        guard let payload = page.payload as? PrintViewPayload, payload.segmentCount > 0 else { return PrintSize(width: 0, height: 0) }
        let sizes = fixedSegmentSizes(page, payload: payload)
        switch part {
        case .element(let index):
            guard sizes.indices.contains(index) else { return PrintSize(width: 0, height: 0) }
            return PrintSize(width: Double(sizes[index].width), height: Double(sizes[index].height))
        case .whole, .header:
            let whole = renderedSize(of: FixedPageBody(payload: payload, range: 0..<payload.segmentCount))
            return PrintSize(width: Double(whole.width), height: Double(whole.height))
        }
    }

    private func fixedSegmentSizes(_ page: PrintFixedPage, payload: PrintViewPayload) -> [CGSize] {
        if let cached = fixed[page.id] { return cached }
        let measured = sizes(of: payload.parts.map { $0() }, width: nil)
        fixed[page.id] = measured
        return measured
    }

    // MARK: Tables

    /// The geometry a table is measured and drawn at, for this content width. `table` is the table with its dropped columns
    /// already removed.
    func tableGeometry(_ table: PrintTable, contentWidth: Double) -> TableGeometry {
        let key = TableKey(id: table.id, titles: table.columns.map(\.title), rowCount: table.rows.count, width: contentWidth)
        if let cached = tables[key] { return cached }
        let natural = naturalColumnWidths(table, key: key)
        let total = natural.reduce(0, +)
        // A table narrower than the content width is stretched to fill it; a wider one keeps its natural width and is scaled
        // by the paginator. Total is at least the minimum column width, so the division is safe.
        let stretch = total > 0 && total < contentWidth ? contentWidth / total : 1
        let widths = natural.map { $0 * stretch }
        let rowViews: [AnyView] =
            [AnyView(TableRowView(cells: table.columns.map(\.title), widths: widths, style: style, isHeader: true, shaded: false))]
            + table.rows.enumerated().map { index, row in
                AnyView(TableRowView(
                    cells: row, widths: widths, style: style, isHeader: false, shaded: index % 2 == 1,
                    cellStyles: PrintSliceView.styles(in: table, row: index)))
            }
        let heights = sizes(of: rowViews, width: widths.reduce(0, +)).map { Double($0.height) }
        let geometry = TableGeometry(
            columnWidths: widths, width: widths.reduce(0, +), headerHeight: heights.first ?? 0, rowHeights: Array(heights.dropFirst()))
        tables[key] = geometry
        return geometry
    }

    /// Each column's natural width: its `widthHint` if it has one, otherwise the widest cell on one line, kept between the
    /// style's minimum and maximum.
    private func naturalColumnWidths(_ table: PrintTable, key: TableKey) -> [Double] {
        let widthKey = TableKey(id: key.id, titles: key.titles, rowCount: key.rowCount, width: 0)
        if let cached = naturalWidths[widthKey] { return cached }
        let columnCount = table.columns.count
        // A column's widest cell is the same whichever other columns are shown, so a table that lost a column to reflow reuses
        // what the full table measured instead of laying out every surviving cell again. Only when titles are unique can a
        // column be told apart by its title.
        let titles = table.columns.map(\.title)
        let cacheable = Set(titles).count == columnCount
        func columnKey(_ index: Int) -> ColumnKey { ColumnKey(id: key.id, rowCount: key.rowCount, title: titles[index]) }
        var widths = Array(repeating: 0.0, count: columnCount)
        var missing: [Int] = []
        for index in 0..<columnCount {
            if cacheable, let known = columnIdeals[columnKey(index)] { widths[index] = known } else { missing.append(index) }
        }
        if !missing.isEmpty {
            var views: [AnyView] = []
            for index in missing { views.append(AnyView(cell(table.columns[index].title, header: true, style: nil))) }
            for (rowIndex, row) in table.rows.enumerated() {
                for index in missing {
                    views.append(AnyView(cell(
                        index < row.count ? row[index] : "", header: false,
                        style: table.cellStyles[PrintCellAddress(row: rowIndex, column: index)])))
                }
            }
            let ideals = sizes(of: views, width: nil).map { Double($0.width) }
            for (position, ideal) in ideals.enumerated() {
                let column = missing[position % missing.count]
                widths[column] = max(widths[column], ideal)
            }
            if cacheable { for index in missing { columnIdeals[columnKey(index)] = widths[index] } }
        }
        let result = table.columns.indices.map { index -> Double in
            if let hint = table.columns[index].widthHint, hint.isFinite, hint > 0 { return hint }
            return min(max(widths[index], style.minimumColumnWidth), style.maximumColumnWidth)
        }
        naturalWidths[widthKey] = result
        return result
    }

    private func cell(_ text: String, header: Bool, style cellStyle: PrintCellStyle?) -> some View {
        TableCellText(text: text, style: style, isHeader: header, ink: style.ink.text, cell: cellStyle).fixedSize()
    }
}

/// A fixed page's segments stacked at their ideal size.
struct FixedPageBody: View {
    let payload: PrintViewPayload
    let range: Range<Int>

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(range), id: \.self) { index in
                if payload.parts.indices.contains(index) {
                    payload.parts[index]()
                }
            }
        }
        .fixedSize()
    }
}
#endif
