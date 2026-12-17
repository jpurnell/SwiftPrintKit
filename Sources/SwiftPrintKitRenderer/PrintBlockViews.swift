#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

// The views one block is drawn with. The measuring engine asks these same views how big they are, so what is measured is what
// is drawn. Each takes an explicit width: the page decides the width, the view never reads the screen.

/// A horizontal rule of an exact weight, drawn as a stroked line along the bottom of a frame at least one point tall.
///
/// A rule is a filled `Rectangle` or a stroke inside a frame of its own weight, and at half a point the frame is rounded to the pixel
/// grid, so some hairlines on a page were not drawn at all (the same table showed a rule under one row and none under the next). A
/// frame of a full point is never rounded away; the line sits on its bottom edge, which is where a row's rule belongs.
struct RuleLine: View {
    let weight: Double
    let color: Color

    var body: some View {
        RuleShape(weight: weight).fill(color).frame(height: max(weight, 1))
    }
}

struct RuleShape: Shape {
    let weight: Double

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.maxY - weight, width: rect.width, height: weight))
    }
}

struct HeadingBlockView: View {
    let heading: PrintHeading
    let style: PrintStyle
    let width: Double

    var body: some View {
        let rule = style.headingRules.rule(forLevel: heading.level)
        let text = Text(heading.text.isEmpty ? " " : heading.text)
            .font(style.font(style.headingSize(level: heading.level), weight: .bold))
            .foregroundStyle(style.ink.text(on: style.ink.paper).color)
            .fixedSize(horizontal: false, vertical: true)
        if let rule, rule.placement == .above {
            VStack(alignment: .leading, spacing: rule.gap) {
                RuleLine(weight: rule.weight, color: style.ink.ink(for: rule.ink).color)
                text.padding(.bottom, 3)
            }
            .frame(width: width, alignment: .topLeading)
        } else {
            text
                .padding(.top, heading.level <= 1 ? 4 : 2)
                .padding(.bottom, 3)
                .frame(width: width, alignment: .topLeading)
                .overlay(alignment: .bottom) {
                    if let rule {
                        RuleLine(weight: rule.weight, color: style.ink.ink(for: rule.ink).color)
                    }
                }
        }
    }
}

/// A label: small tracked capitals in the secondary ink, as the style's label role sets them (or, with no label role, the 0.9 look:
/// semibold body type in the body ink).
struct LabelText: View {
    let text: String
    let style: PrintStyle
    var ink: PrintColor?

    var body: some View {
        if let label = style.label {
            Text(label.uppercase ? text.uppercased() : text)
                .font(style.font(label.size, weight: .semibold))
                .tracking(label.tracking)
                .foregroundStyle((ink ?? PrintColor.readableText(preferring: style.ink.secondaryText, on: style.ink.paper)).color)
        } else {
            Text(text)
                .font(style.font(style.bodySize, weight: .semibold))
                .foregroundStyle((ink ?? style.ink.text(on: style.ink.paper)).color)
        }
    }
}

/// A status marker: a small vector shape, one per tone, so a grayscale printout still tells the statuses apart.
struct MarkerView: View {
    let shape: PrintMarkerShape
    let color: PrintColor
    let size: Double

    var body: some View {
        Group {
            switch shape {
            case .circle: Circle().fill(color.color)
            case .ring: Circle().strokeBorder(color.color, lineWidth: max(0.75, size / 7))
            case .square: Rectangle().fill(color.color)
            case .triangle: MarkerTriangle().fill(color.color)
            case .diamond: MarkerDiamond().fill(color.color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct MarkerTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

struct MarkerDiamond: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

extension PrintMarker {
    func shape(for tone: PrintTone) -> PrintMarkerShape {
        switch self {
        case .tone: tone.markerShape
        case .shape(let shape): shape
        }
    }
}

/// An outlined chip: the words in the body ink, the outline (and marker) in the tone's ink, no fill. The words are always there.
struct ChipView: View {
    let text: String
    let tone: PrintTone
    let marker: PrintMarker?
    let style: PrintStyle

    var body: some View {
        let outline = style.ink.ink(for: tone)
        let size = style.captionSize
        HStack(spacing: size * 0.35) {
            if let marker {
                MarkerView(shape: marker.shape(for: tone), color: outline, size: size * 0.7)
            }
            Text(text.isEmpty ? " " : text)
                .font(style.font(size, weight: .semibold))
                .foregroundStyle(style.ink.text(on: style.ink.paper).color)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, size * 0.6)
        .padding(.vertical, size * 0.2)
        .overlay(Rectangle().strokeBorder(outline.color, lineWidth: 0.75))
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
            LabelText(text: pair.key.isEmpty ? " " : pair.key, style: style)
                .multilineTextAlignment(.leading)
            if let tone = pair.chipTone {
                ChipView(text: pair.value, tone: tone, marker: nil, style: style)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(pair.value.isEmpty ? " " : pair.value)
                    .font(style.font(style.bodySize))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.leading)
            }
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

/// One table cell's text, as the measuring and the drawing both build it: plain, in a tone's ink, or as an outlined chip, with an
/// optional marker. A header cell is a label when the style has a label role.
struct TableCellText: View {
    let text: String
    let style: PrintStyle
    let isHeader: Bool
    let ink: PrintColor
    var cell: PrintCellStyle?
    /// What the cell sits on, so a tone's ink is checked against it.
    var fill: PrintColor?

    var body: some View {
        content
            .multilineTextAlignment(.leading)
            .padding(.horizontal, style.cellInsetX)
            .padding(.vertical, style.cellInsetY)
    }

    @ViewBuilder private var content: some View {
        if isHeader {
            if style.label != nil {
                LabelText(text: text.isEmpty ? " " : text, style: style, ink: PrintColor.readableText(preferring: style.ink.secondaryText, on: fill ?? style.ink.paper))
            } else {
                Text(text.isEmpty ? " " : text)
                    .font(style.font(style.bodySize, weight: .semibold))
                    .lineSpacing(style.lineSpacing)
                    .foregroundStyle(ink.color)
            }
        } else if let cell, cell.chip, let tone = cell.tone {
            ChipView(text: text, tone: tone, marker: cell.marker, style: style)
        } else if let cell, cell.tone != nil || cell.marker != nil {
            let tone = cell.tone ?? .neutral
            let toneInk = PrintColor.readableText(preferring: style.ink.ink(for: tone), on: fill ?? style.ink.paper)
            HStack(alignment: .firstTextBaseline, spacing: style.bodySize * 0.35) {
                if let marker = cell.marker {
                    MarkerView(shape: marker.shape(for: tone), color: toneInk, size: style.bodySize * 0.6)
                }
                Text(text.isEmpty ? " " : text)
                    .font(style.font(style.bodySize, weight: cell.tone == nil ? .regular : .semibold))
                    .lineSpacing(style.lineSpacing)
                    .foregroundStyle(toneInk.color)
            }
        } else {
            Text(text.isEmpty ? " " : text)
                .font(style.font(style.bodySize))
                .lineSpacing(style.lineSpacing)
                .foregroundStyle(ink.color)
        }
    }
}

/// One table row at fixed column widths. A row is as tall as its tallest cell and every cell is top aligned.
struct TableRowView: View {
    let cells: [String]
    let widths: [Double]
    let style: PrintStyle
    let isHeader: Bool
    let shaded: Bool
    var cellStyles: [Int: PrintCellStyle] = [:]

    var body: some View {
        let fill = isHeader ? style.ink.headerFill : (shaded ? style.ink.stripeFill : style.ink.paper)
        let ink = style.ink.text(on: fill)
        // With a label role the header is ruled under in the body ink and the rows by hairlines: the Swiss look. Without, the 0.9 look.
        let ruled = style.label != nil
        let ruleColor: Color = ruled && isHeader ? style.ink.text.color : style.ink.rule.color(opacity: isHeader || ruled ? 1 : 0.5)
        let ruleHeight = ruled ? (isHeader ? 1 : style.rules.hairline) : (isHeader ? 1 : 0.5)
        HStack(alignment: .top, spacing: 0) {
            ForEach(cells.indices, id: \.self) { column in
                TableCellText(
                    text: cells[column], style: style, isHeader: isHeader, ink: ink, cell: cellStyles[column], fill: fill)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: column < widths.count ? widths[column] : 0, alignment: .topLeading)
            }
        }
        .background(fill.color)
        .overlay(alignment: .bottom) {
            RuleLine(weight: ruleHeight, color: ruleColor)
        }
    }
}

// MARK: Cards and the masthead

/// One card: the heavy rule across the top, a label and a chip, the title, a description in the secondary ink and a footer set off by
/// a hairline. No fill, no border, no shadow: the page is the surface, and state is the chip's words.
struct CardView: View {
    let card: PrintCard
    let style: PrintStyle
    let width: Double

    var body: some View {
        let secondary = PrintColor.readableText(preferring: style.ink.secondaryText, on: style.ink.paper)
        VStack(alignment: .leading, spacing: 0) {
            RuleLine(weight: style.rules.section, color: style.ink.text.color)
            VStack(alignment: .leading, spacing: style.bodySize * 0.45) {
                if card.label != nil || card.chip != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        if let label = card.label { LabelText(text: label, style: style) }
                        Spacer(minLength: 6)
                        if let chip = card.chip { ChipView(text: chip.text, tone: chip.tone, marker: chip.marker, style: style) }
                    }
                }
                Text(card.title.isEmpty ? " " : card.title)
                    .font(style.font(style.headingSize(level: 2), weight: .bold))
                    .foregroundStyle(style.ink.text(on: style.ink.paper).color)
                    .fixedSize(horizontal: false, vertical: true)
                if let description = card.description, !description.isEmpty {
                    Text(description)
                        .font(style.font(style.bodySize))
                        .lineSpacing(style.lineSpacing)
                        .foregroundStyle(secondary.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let footer = card.footer, !footer.isEmpty {
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: style.bodySize * 0.3) {
                        RuleLine(weight: style.rules.hairline, color: style.ink.text.color)
                        Text(footer)
                            .font(style.font(style.captionSize))
                            .foregroundStyle(secondary.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, style.bodySize * 0.2)
                }
            }
            .padding(.vertical, style.bodySize * 0.7)
        }
        .frame(width: width, alignment: .topLeading)
    }
}

/// One row of a card grid: its cards side by side at the card width, all as tall as the row, the footers on one line.
struct CardRowView: View {
    let cards: [PrintCard]
    let columns: Int
    let style: PrintStyle
    let cardWidth: Double
    let gutter: Double
    let height: Double

    var body: some View {
        HStack(alignment: .top, spacing: gutter) {
            ForEach(cards.indices, id: \.self) { index in
                CardView(card: cards[index], style: style, width: cardWidth).frame(height: height, alignment: .top)
            }
            ForEach(0..<max(0, columns - cards.count), id: \.self) { _ in
                Color.clear.frame(width: cardWidth, height: height)
            }
        }
        .frame(alignment: .topLeading)
    }
}

/// The first-page block: a heavy rule, the title, a subtitle, and a row of counts, each a figure over its label.
struct MastheadView: View {
    let masthead: PrintMasthead
    let style: PrintStyle
    let width: Double

    var body: some View {
        let secondary = PrintColor.readableText(preferring: style.ink.secondaryText, on: style.ink.paper)
        let titleSize = style.titleSize ?? style.bodySize * 2
        VStack(alignment: .leading, spacing: 0) {
            RuleLine(weight: style.rules.section, color: style.ink.text.color)
            VStack(alignment: .leading, spacing: style.bodySize * 0.5) {
                Text(masthead.title.isEmpty ? " " : masthead.title)
                    .font(style.font(titleSize, weight: .bold))
                    .foregroundStyle(style.ink.text(on: style.ink.paper).color)
                    .fixedSize(horizontal: false, vertical: true)
                if !masthead.subtitle.isEmpty {
                    Text(masthead.subtitle)
                        .font(style.font(style.bodySize))
                        .foregroundStyle(secondary.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !masthead.facts.isEmpty {
                    HStack(alignment: .top, spacing: style.bodySize * 2.2) {
                        ForEach(masthead.facts.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(masthead.facts[index].value.isEmpty ? " " : masthead.facts[index].value)
                                    .font(style.font(style.headingSize(level: 1), weight: .semibold))
                                    .foregroundStyle(style.ink.text(on: style.ink.paper).color)
                                LabelText(text: masthead.facts[index].label.isEmpty ? " " : masthead.facts[index].label, style: style)
                            }
                            .fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.top, style.bodySize * 0.3)
                }
            }
            .padding(.top, style.bodySize * 0.8)
            .padding(.bottom, style.bodySize * 0.7)
        }
        .frame(width: width, alignment: .topLeading)
    }
}

extension PrintColor {
    /// The SwiftUI colour at an opacity.
    func color(opacity: Double) -> Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, opacity: opacity)
    }
}
#endif
