#if canImport(SwiftUI)
import SwiftPrintKit
import SwiftUI

/// The SwiftUI content of a fixed page, as the opaque payload a `PrintFixedPage` carries.
///
/// A fixed page is drawn at the **ideal size** of its view: give it a `.frame(width:height:)` to fix that size. The planner
/// then scales it down to fit the page, within the legibility floor, or refuses it with
/// `PrintError.cannotFit`. A payload made of several segments may instead flow between
/// segments when it cannot be scaled to fit.
///
/// ```swift
/// import SwiftPrintKit
/// import SwiftPrintKitRenderer
/// import SwiftUI
///
/// let summary = PrintViewPayload {
///     VStack { Text("Tasting 12").font(.title) }.frame(width: 640, height: 820)
/// }
/// let block = PrintBlock.fixedPage(.swiftUI(id: "summary", summary))
/// ```
///
/// Keep the content to plain stacks and shapes, text and Charts: `ScrollView`, `List` and `Table` do not render offscreen.
public struct PrintViewPayload: Sendable {
    let parts: [@MainActor @Sendable () -> AnyView]

    /// A single-segment payload.
    ///
    /// - Parameter content: Builds the view. It runs on the main actor, possibly more than once (once to measure, once to draw).
    public init<Content: View>(@ViewBuilder _ content: @escaping @MainActor @Sendable () -> Content) {
        parts = [{ AnyView(content()) }]
    }

    /// A payload of several segments, drawn top to bottom, between any two of which the page may break.
    ///
    /// - Parameter segments: The segments in order. An empty array makes a payload with no segments, which cannot be drawn.
    public init(segments: [PrintViewPayload]) {
        parts = segments.flatMap(\.parts)
    }

    /// How many segments the payload has.
    public var segmentCount: Int { parts.count }
}

extension PrintFixedPage {
    /// A fixed page drawn from SwiftUI content.
    ///
    /// - Parameters:
    ///   - id: The block's identifier.
    ///   - payload: The content.
    ///   - splittable: Whether a payload with more than one segment may break between segments when it cannot be scaled to
    ///     fit. `false` makes it atomic.
    ///   - nominalTypeSize: The smallest type size in the content at scale 1, in points; the legibility floor is taken
    ///     against it. `nil` uses the paginator's nominal size.
    public static func swiftUI(
        id: String, _ payload: PrintViewPayload, splittable: Bool = true, nominalTypeSize: Double? = nil
    ) -> PrintFixedPage {
        let split: FixedPageSplit = splittable && payload.segmentCount > 1 ? .segments(payload.segmentCount) : .never
        return PrintFixedPage(id: id, payload: payload, split: split, nominalTypeSize: nominalTypeSize)
    }
}
#endif
