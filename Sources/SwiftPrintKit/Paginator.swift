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

    /// Creates options. Defaults: 11 pt content, an 8 pt floor, a 60 page ceiling, 8 pt between blocks.
    public init(nominalTypeSize: Double = 11, minimumTypeSize: Double = 8, pageLimit: Int = 60, blockSpacing: Double = 8) {
        self.nominalTypeSize = nominalTypeSize
        self.minimumTypeSize = minimumTypeSize
        self.pageLimit = pageLimit
        self.blockSpacing = blockSpacing
    }
}

/// Lays a document out on pages: reflow, then scale within a legibility floor, then paginate.
public struct Paginator: Sendable {
    /// Creates a paginator.
    public init(measuring: any PrintMeasuring, options: PaginationOptions = PaginationOptions()) {}

    /// Plans the pages for a document.
    public func paginate(_ document: PrintDocument, on paper: PaperSize) throws -> PrintPlan {
        throw PrintError.emptyDocument
    }
}
