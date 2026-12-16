import Foundation

/// Why a document could not be laid out. A failure is always one of these, never an empty or truncated result.
public enum PrintError: Error, Sendable, Hashable {
    /// A block cannot fit and cannot split.
    ///
    /// `minimumScale` is the uniform scale the block would have needed to fit; it is below the legibility floor, which is why
    /// the block was refused rather than shrunk.
    case cannotFit(block: String, minimumScale: Double)
    /// The document needs more pages than the ceiling allows.
    case tooManyPages(limit: Int)
    /// The paper has no usable content area (a zero, negative or non-finite size, or margins that consume the page).
    case invalidPaper(String)
    /// The options are not usable (for example a non-positive type size or a page limit below 1).
    case invalidOptions(String)
    /// A table row does not have one cell per column.
    case malformedTable(block: String, row: Int)
    /// A fixed page declares a split with no segments.
    case invalidSplit(block: String)
    /// The document has nothing to print.
    case emptyDocument
    /// A renderer could not produce the file: no drawing context, a page that never drew, or a result that does not match
    /// the plan. There is never an empty file in place of this.
    case renderFailed(String)
}

extension PrintError: CustomStringConvertible {
    /// A one-line description for logs and alerts.
    public var description: String {
        switch self {
        case .cannotFit(let block, let minimumScale):
            "cannot fit \(block): it would need a scale of \(minimumScale), below the legibility floor, and it cannot be split"
        case .tooManyPages(let limit):
            "the document needs more than \(limit) pages"
        case .invalidPaper(let reason):
            "invalid paper: \(reason)"
        case .invalidOptions(let reason):
            "invalid options: \(reason)"
        case .malformedTable(let block, let row):
            "table \(block) row \(row) does not have one cell per column"
        case .invalidSplit(let block):
            "fixed page \(block) declares a split with no segments"
        case .emptyDocument:
            "the document has nothing to print"
        case .renderFailed(let reason):
            "rendering failed: \(reason)"
        }
    }
}
