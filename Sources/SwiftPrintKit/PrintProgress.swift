import Foundation

/// How far a plan or an export has got, for a progress bar.
///
/// A value is `Sendable` and cheap, and is handed to the `progress` closure of ``Paginator/paginate(_:on:progress:)`` (and of the
/// renderer's `PDFExporter.export(_:paper:attributes:progress:)`) after each unit of work. Within one phase the counts only grow.
/// An export has two phases, in order: ``Phase/planning`` (every block is measured and placed) and ``Phase/rendering`` (each
/// planned page is drawn). The pages are not known until planning ends, so ``pageCount`` is `nil` until then.
///
/// ```swift
/// import SwiftPrintKit
///
/// let paginator = Paginator(measuring: FixedPrintMeasuring())
/// let document = PrintDocument(
///     title: "Report", sections: [PrintSection(id: "s", title: "", blocks: [.callout(PrintCallout(id: "n", text: "Note."))])])
/// let plan = try await paginator.paginate(document, on: .usLetter) { progress in
///     print(progress.phase, progress.fraction)
/// }
/// print(plan.pages.count)
/// ```
public struct PrintProgress: Sendable, Hashable {
    /// What the work is doing.
    public enum Phase: Sendable, Hashable {
        /// Measuring blocks and laying them out on pages.
        case planning
        /// Drawing the planned pages.
        case rendering
    }

    /// The share of ``fraction`` that planning accounts for. Planning is the larger part of a typical export (measuring every
    /// block through SwiftUI), so the bar is weighted to match; it is an estimate, never a promise of time.
    public static let planningShare = 0.6

    /// The current phase.
    public var phase: Phase
    /// How many blocks (a section's heading counts as one) have been measured.
    public var blocksPlanned: Int
    /// How many blocks the document has.
    public var blockCount: Int
    /// While planning, the pages placed so far; while rendering, the pages drawn so far.
    public var pagesDone: Int
    /// The number of pages in the plan, or `nil` while it is not yet known.
    public var pageCount: Int?

    /// Creates a progress value.
    public init(phase: Phase, blocksPlanned: Int, blockCount: Int, pagesDone: Int = 0, pageCount: Int? = nil) {
        self.phase = phase
        self.blocksPlanned = blocksPlanned
        self.blockCount = blockCount
        self.pagesDone = pagesDone
        self.pageCount = pageCount
    }

    /// An estimate of the whole job from 0 to 1: planning counts for ``planningShare`` of it, rendering for the rest. It never
    /// decreases over an export, and is exactly 1 when the last page has been drawn.
    public var fraction: Double {
        switch phase {
        case .planning:
            guard blockCount > 0 else { return 0 }
            return Self.planningShare * min(1, Double(blocksPlanned) / Double(blockCount))
        case .rendering:
            guard let pageCount, pageCount > 0 else { return Self.planningShare }
            return Self.planningShare + (1 - Self.planningShare) * min(1, Double(pagesDone) / Double(pageCount))
        }
    }
}
