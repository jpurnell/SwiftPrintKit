#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

// The views one block is drawn with. The measuring engine asks these same views how big they are, so what is measured is what
// is drawn. Each takes an explicit width: the page decides the width, the view never reads the screen.

struct HeadingBlockView: View {
    let heading: PrintHeading
    let style: PrintStyle
    let width: Double

    var body: some View {
        Text(heading.text.isEmpty ? " " : heading.text)
            .font(style.font(style.headingSize(level: heading.level), weight: .bold))
            .foregroundStyle(style.ink.text(on: style.ink.paper).color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, heading.level <= 1 ? 4 : 2)
            .padding(.bottom, 3)
            .frame(width: width, alignment: .topLeading)
            .overlay(alignment: .bottom) {
                if heading.level <= 1 {
                    Rectangle().fill(style.ink.rule.color).frame(height: 0.75)
                }
            }
    }
}

struct ParagraphBlockView: View {
    let text: String
    let style: PrintStyle
    let width: Double

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(style.font(style.bodySize))
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(style.ink.text(on: style.ink.paper).color)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, style.paragraphSpacing)
            .frame(width: width, alignment: .topLeading)
    }
}

/// The marker above a later chunk of a paragraph that did not fit one page: a small, muted, italic "(continued)" in a band of
/// the height the paginator reserved for it (``PaginationOptions/continuationMarkerHeight``), so it costs the page exactly what
/// the plan said.
struct ContinuedMarkerView: View {
    let style: PrintStyle
    let width: Double
    let height: Double

    var body: some View {
        Text("(continued)")
            .font(style.font(style.captionSize))
            .italic()
            .foregroundStyle(style.ink.text(on: style.ink.paper).color.opacity(0.7))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: width, height: height, alignment: .leading)
    }
}

struct CalloutBlockView: View {
    let callout: PrintCallout
    let style: PrintStyle
    let width: Double

    var body: some View {
        let fill = style.ink.fill(for: callout.severity)
        let ink = style.ink.text(on: fill).color
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(callout.severity.label)
                .font(style.font(style.bodySize, weight: .bold))
                .foregroundStyle(ink)
                .fixedSize()
            Text(callout.text.isEmpty ? " " : callout.text)
                .font(style.font(style.bodySize))
                .lineSpacing(style.lineSpacing)
                .foregroundStyle(ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(width: width, alignment: .topLeading)
        .background(fill.color)
        .overlay(Rectangle().strokeBorder(style.ink.rule.color, lineWidth: 0.75))
    }
}

/// One key-value pair. Beside each other when the width allows, the value under the key when it does not.
struct KeyValueBlockView: View {
    let pair: PrintKeyValue
    let style: PrintStyle
    let keyWidth: Double
    let width: Double

    var body: some View {
        let ink = style.ink.text(on: style.ink.paper).color
        KeyValueLayout(keyWidth: keyWidth, stackedBelow: style.stackedPairWidth, gap: 8) {
            Text(pair.key.isEmpty ? " " : pair.key)
                .font(style.font(style.bodySize, weight: .semibold))
                .foregroundStyle(ink)
                .multilineTextAlignment(.leading)
            Text(pair.value.isEmpty ? " " : pair.value)
                .font(style.font(style.bodySize))
                .foregroundStyle(ink)
                .multilineTextAlignment(.leading)
        }
        .padding(.bottom, 2)
        .frame(width: width, alignment: .topLeading)
    }
}

/// Places a key and a value side by side, or one over the other when the proposed width is below `stackedBelow`.
struct KeyValueLayout: Layout {
    var keyWidth: Double
    var stackedBelow: Double
    var gap: Double

    private func stacked(_ width: Double) -> Bool { width < stackedBelow }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width ?? stackedBelow
        if stacked(width) {
            let key = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let value = subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
            return CGSize(width: width, height: key.height + value.height)
        }
        let valueWidth = max(1, width - keyWidth - gap)
        let key = subviews[0].sizeThatFits(ProposedViewSize(width: keyWidth, height: nil))
        let value = subviews[1].sizeThatFits(ProposedViewSize(width: valueWidth, height: nil))
        return CGSize(width: width, height: max(key.height, value.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        if stacked(bounds.width) {
            let key = subviews[0].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.minY + key.height), anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: nil))
            return
        }
        let valueWidth = max(1, bounds.width - keyWidth - gap)
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: keyWidth, height: nil))
        subviews[1].place(
            at: CGPoint(x: bounds.minX + keyWidth + gap, y: bounds.minY), anchor: .topLeading,
            proposal: ProposedViewSize(width: valueWidth, height: nil))
    }
}

/// One table cell's text, as the measuring and the drawing both build it.
struct TableCellText: View {
    let text: String
    let style: PrintStyle
    let isHeader: Bool
    let ink: PrintColor

    var body: some View {
        Text(text.isEmpty ? " " : text)
            .font(style.font(style.bodySize, weight: isHeader ? .semibold : .regular))
            .lineSpacing(style.lineSpacing)
            .foregroundStyle(ink.color)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, style.cellInsetX)
            .padding(.vertical, style.cellInsetY)
    }
}

/// One table row at fixed column widths. A row is as tall as its tallest cell and every cell is top aligned.
struct TableRowView: View {
    let cells: [String]
    let widths: [Double]
    let style: PrintStyle
    let isHeader: Bool
    let shaded: Bool

    var body: some View {
        let fill = isHeader ? style.ink.headerFill : (shaded ? style.ink.stripeFill : style.ink.paper)
        let ink = style.ink.text(on: fill)
        HStack(alignment: .top, spacing: 0) {
            ForEach(cells.indices, id: \.self) { column in
                TableCellText(text: cells[column], style: style, isHeader: isHeader, ink: ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: column < widths.count ? widths[column] : 0, alignment: .topLeading)
            }
        }
        .background(fill.color)
        .overlay(alignment: .bottom) {
            Rectangle().fill(style.ink.rule.color.opacity(isHeader ? 1 : 0.5)).frame(height: isHeader ? 1 : 0.5)
        }
    }
}
#endif
