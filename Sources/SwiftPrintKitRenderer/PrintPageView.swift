#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

/// One page of a plan, drawn: the header and footer in the margins, and every placement where the plan put it.
///
/// The page is always drawn in the light appearance on the style's paper colour. Its size is exactly the paper's, so an
/// `ImageRenderer` over it produces one PDF page of the right media box.
struct PrintPageView: View {
    let page: PrintPage
    let pageCount: Int
    let document: PrintDocument
    let paper: PaperSize
    let style: PrintStyle
    let blockSpacing: Double
    let measuring: SwiftUIPrintMeasuring

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            VStack(alignment: .leading, spacing: blockSpacing) {
                ForEach(page.placements.indices, id: \.self) { index in
                    PrintSliceView(
                        placement: page.placements[index], document: document, contentWidth: paper.contentWidth, style: style,
                        measuring: measuring)
                }
            }
            .frame(width: paper.contentWidth, height: paper.contentHeight, alignment: .topLeading)
            footer
        }
        .padding(.leading, paper.margins.leading)
        .frame(width: paper.pageWidth, height: paper.pageHeight, alignment: .topLeading)
        .background(style.ink.paper.color)
        .environment(\.colorScheme, .light)
    }

    /// The gap between the header or footer line and the content, from the top margin; never negative, at most 14 points.
    private var furnitureInset: Double {
        let room = (paper.margins.top - style.captionSize * 1.25) / 2
        guard !room.isNaN else { return 0 }
        return max(0, min(14, room))
    }

    @ViewBuilder private var header: some View {
        if style.showsPageFurniture {
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                Text(document.title)
                    .font(style.font(style.captionSize, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                if !document.subtitle.isEmpty {
                    Text(document.subtitle)
                        .font(style.font(style.captionSize))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            .foregroundStyle(style.ink.text(on: style.ink.paper).color.opacity(0.85))
            .padding(.bottom, furnitureInset)
            .frame(width: paper.contentWidth, height: paper.margins.top, alignment: .bottomLeading)
        } else {
            Color.clear.frame(width: paper.contentWidth, height: paper.margins.top)
        }
    }

    @ViewBuilder private var footer: some View {
        if style.showsPageFurniture {
            HStack {
                Spacer(minLength: 0)
                Text("Page \(page.number) of \(pageCount)")
                    .font(style.font(style.captionSize))
                    .lineLimit(1)
            }
            .foregroundStyle(style.ink.text(on: style.ink.paper).color.opacity(0.85))
            .padding(.top, furnitureInset)
            .frame(width: paper.contentWidth, height: paper.margins.bottom, alignment: .topLeading)
        } else {
            Color.clear.frame(width: paper.contentWidth, height: paper.margins.bottom)
        }
    }
}

/// One placement: a slice of one block, laid out at its natural width and scaled as the plan says.
struct PrintSliceView: View {
    let placement: PrintPlacement
    let document: PrintDocument
    let contentWidth: Double
    let style: PrintStyle
    let measuring: SwiftUIPrintMeasuring

    var body: some View {
        let isFixedPage = placement.kind == "fixedPage"
        let anchor: UnitPoint = isFixedPage ? .top : .topLeading
        let alignment: Alignment = isFixedPage ? .top : .topLeading
        Group {
            if placement.scale < 1 {
                content.scaleEffect(placement.scale, anchor: anchor)
            } else {
                content
            }
        }
        .frame(width: contentWidth, height: placement.height, alignment: alignment)
    }

    @ViewBuilder private var content: some View {
        if let block = block {
            switch block {
            case .heading(let heading):
                HeadingBlockView(heading: heading, style: style, width: contentWidth)
            case .callout(let callout):
                CalloutBlockView(callout: callout, style: style, width: contentWidth)
            case .paragraphs(let value):
                VStack(alignment: .leading, spacing: 0) {
                    if placement.continuationMarkerHeight > 0 {
                        ContinuedMarkerView(style: style, width: contentWidth, height: placement.continuationMarkerHeight)
                    }
                    ForEach(clamped(placement.elements, count: value.paragraphs.count), id: \.self) { index in
                        ParagraphBlockView(text: Self.shown(value, index, placement), style: style, width: contentWidth)
                    }
                }
            case .keyValues(let value):
                let keyWidth = measuring.keyColumnWidth(value, width: contentWidth)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(clamped(placement.elements, count: value.pairs.count), id: \.self) { index in
                        KeyValueBlockView(pair: value.pairs[index], style: style, keyWidth: keyWidth, width: contentWidth)
                    }
                }
            case .table(let table):
                tableSlice(table)
            case .fixedPage(let page):
                if let payload = page.payload as? PrintViewPayload {
                    FixedPageBody(payload: payload, range: placement.elements.clamped(to: 0..<payload.segmentCount))
                }
            case .cardGrid, .masthead, .group:
                EmptyView()
            }
        }
    }

    @ViewBuilder private func tableSlice(_ table: PrintTable) -> some View {
        let reduced = Self.reduce(table, to: placement.visibleColumns)
        let geometry = measuring.tableGeometry(reduced, contentWidth: contentWidth)
        VStack(alignment: .leading, spacing: 0) {
            if placement.includesHeader {
                TableRowView(
                    cells: reduced.columns.map(\.title), widths: geometry.columnWidths, style: style, isHeader: true, shaded: false)
            }
            ForEach(clamped(placement.elements, count: reduced.rows.count), id: \.self) { index in
                TableRowView(
                    cells: reduced.rows[index], widths: geometry.columnWidths, style: style, isHeader: false,
                    shaded: index % 2 == 1)
            }
        }
        .frame(width: geometry.width, alignment: .topLeading)
    }

    private var block: PrintBlock? {
        guard document.sections.indices.contains(placement.sectionIndex) else { return nil }
        let section = document.sections[placement.sectionIndex]
        guard let blockIndex = placement.blockIndex else {
            return .heading(PrintHeading(id: placement.blockID, text: section.title, level: 1))
        }
        return section.blocks.indices.contains(blockIndex) ? section.blocks[blockIndex] : nil
    }

    /// The text of one paragraph as drawn: all of it, or a chunk of it without the white space it ends in (the paginator measured
    /// the chunk without it, and a trailing space must not wrap onto a line of its own).
    private static func shown(_ value: PrintParagraphs, _ index: Int, _ placement: PrintPlacement) -> String {
        var text = value.text(at: index, characters: placement.textRange)
        guard placement.textRange != nil else { return text }
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return text
    }

    private func clamped(_ range: Range<Int>, count: Int) -> [Int] {
        Array(range.clamped(to: 0..<max(count, 0)))
    }

    static func reduce(_ table: PrintTable, to visible: [Int]) -> PrintTable {
        let columns = visible.filter { table.columns.indices.contains($0) }
        return PrintTable(
            id: table.id, columns: columns.map { table.columns[$0] },
            rows: table.rows.map { row in columns.compactMap { row.indices.contains($0) ? row[$0] : nil } })
    }
}
#endif
