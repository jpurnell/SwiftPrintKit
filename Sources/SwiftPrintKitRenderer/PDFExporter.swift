#if canImport(SwiftUI)
import CoreGraphics
import Foundation
import SwiftPrintKit
import SwiftUI

/// The document properties written into the PDF. Nothing is hard-coded: an app names itself.
///
/// ```swift
/// import SwiftPrintKitRenderer
///
/// let attributes = PDFAttributes(subject: "Tasting 12", creator: "My App", keywords: ["Bordeaux", "2019"])
/// ```
public struct PDFAttributes: Sendable, Hashable {
    /// The title. `nil` uses the document's title.
    public var title: String?
    /// The subject.
    public var subject: String?
    /// The author.
    public var author: String?
    /// The application that made the file. `nil` leaves it to the system.
    public var creator: String?
    /// The keywords.
    public var keywords: [String]

    /// Creates a set of attributes.
    public init(
        title: String? = nil, subject: String? = nil, author: String? = nil, creator: String? = nil, keywords: [String] = []
    ) {
        self.title = title
        self.subject = subject
        self.author = author
        self.creator = creator
        self.keywords = keywords
    }
}

/// A finished PDF and what was done to make it.
public struct PrintedDocument: Sendable {
    /// The PDF file's bytes. Never empty: an export that cannot produce a file throws instead.
    public let data: Data
    /// The pages, and every block that was scaled, split or lost columns.
    public let report: PrintReport

    /// The number of pages in the PDF.
    public var pageCount: Int { report.pageCount }

    init(data: Data, report: PrintReport) {
        self.data = data
        self.report = report
    }
}

/// Renders a `PrintDocument` to a multi-page, vector PDF held in memory.
///
/// The exporter plans the pages with `Paginator` (reflow, then scale within the floor, then paginate), using
/// ``SwiftUIPrintMeasuring`` so the plan is made from SwiftUI's own layout, then draws each planned page with `ImageRenderer`
/// into one `CGContext`. Text is real, selectable text and Charts stay vector. The file is built in memory and never touches a
/// path, so there is no container to be unavailable.
///
/// Every failure is a `PrintError`, and there is no path that returns an empty file: an unusable paper,
/// style or options, an empty document, a block that cannot fit, too many pages, or a drawing that did not produce the
/// planned pages all throw. The result is read back (page count) before it is returned.
///
/// ```swift
/// import SwiftPrintKit
/// import SwiftPrintKitRenderer
///
/// @MainActor func render() throws -> Data {
///     let note = PrintCallout(id: "note", text: "Quarterly figures.")
///     let document = PrintDocument(
///         title: "Report", sections: [PrintSection(id: "s", title: "Summary", blocks: [.callout(note)])])
///     let printed = try PDFExporter().export(document, paper: .a4.landscape(), attributes: PDFAttributes(creator: "My App"))
///     print(printed.report.pageCount, printed.report.blocksWithDroppedColumns.map { $0.blockID })
///     return printed.data
/// }
/// ```
public struct PDFExporter: Sendable {
    /// The look of the pages.
    public var style: PrintStyle
    /// The floor, the page ceiling and the spacing the plan is made with.
    public var options: PaginationOptions
    /// Whether a table that lost columns to the paper's width says so on the page, in a note after it. On by default: a
    /// printout is handed to people who never see the `PrintReport`, and must not look complete when it is not.
    public var notesDroppedColumns: Bool

    /// Creates an exporter.
    ///
    /// - Parameters:
    ///   - style: How pages look.
    ///   - options: Pagination options. `nil` uses the defaults with the nominal type size set to the smallest type the style sets in
    ///     content (``PrintStyle/smallestContentSize``: the body, or the label role's size), so the legibility floor is taken against
    ///     the type the page actually uses and no label is ever scaled below 8 pt.
    ///   - notesDroppedColumns: Whether to print a note under a table that lost columns.
    public init(style: PrintStyle = .standard, options: PaginationOptions? = nil, notesDroppedColumns: Bool = true) {
        self.style = style
        self.options = options ?? PaginationOptions(nominalTypeSize: style.smallestContentSize)
        self.notesDroppedColumns = notesDroppedColumns
    }

    /// Renders a document.
    ///
    /// - Parameters:
    ///   - document: What to print.
    ///   - paper: The paper, orientation and margins. Every page's media box is the paper's page size.
    ///   - attributes: The PDF's document properties.
    /// - Returns: The PDF bytes and the `PrintReport`.
    /// - Throws: `PrintError`: `emptyDocument`, `cannotFit`, `tooManyPages`, `invalidPaper`, `invalidOptions`,
    ///   `malformedTable`, `invalidSplit`, or `renderFailed`.
    @MainActor
    public func export(
        _ document: PrintDocument, paper: PaperSize, attributes: PDFAttributes = PDFAttributes()
    ) throws -> PrintedDocument {
        try validate(document, paper: paper)
        let measuring = SwiftUIPrintMeasuring(style: style)
        let paginator = Paginator(measuring: measuring, options: options)
        var plan = try paginator.paginate(document, on: paper)
        var printable = document
        let dropped = plan.report.blocksWithDroppedColumns
        if notesDroppedColumns, !dropped.isEmpty {
            // Planned again with the notes in place: a note only follows a table that already lost the same columns, so the
            // reflow decisions do not change, and the report describes the pages that are drawn.
            printable = Self.addingDroppedColumnNotes(to: document, dropped: dropped)
            plan = try paginator.paginate(printable, on: paper)
        }
        guard !plan.pages.isEmpty else { throw PrintError.emptyDocument }
        let canvas = try PDFCanvas(paper: paper, attributes: attributes, document: printable)
        for page in plan.pages { try canvas.draw(page, of: plan, document: printable, paper: paper, style: style, options: options, measuring: measuring) }
        let data = canvas.finish()
        try Self.verify(data, pageCount: plan.pages.count, paper: paper)
        return PrintedDocument(data: data, report: plan.report)
    }

    /// Renders a document without holding the main actor for the whole job: it suspends between blocks while planning and between
    /// pages while drawing, so input and animation run in between, and it stops when the task is cancelled.
    ///
    /// The result is the same as ``export(_:paper:attributes:)``: the same measurements, the same plan, the same pages. The work
    /// still runs on the main actor, because SwiftUI's `ImageRenderer` must; what changes is that it is cut into turns. One block's
    /// measurement and one page's drawing are each a single uninterrupted turn, so the longest freeze is the cost of the largest
    /// block or page, not of the document.
    ///
    /// Cancelling the task makes the call throw `CancellationError` (not a `PrintError`; it is what a caller of structured
    /// concurrency already handles). A cancelled export never returns bytes: the file is only finished after the last page, and a
    /// cancellation check follows every suspension, including the one after the last page.
    ///
    /// ```swift
    /// import SwiftPrintKit
    /// import SwiftPrintKitRenderer
    ///
    /// @MainActor func render(_ document: PrintDocument, update: @escaping @MainActor (Double) -> Void) async throws -> Data {
    ///     let printed = try await PDFExporter().export(document, paper: .a4) { progress in
    ///         update(progress.fraction)
    ///     }
    ///     return printed.data
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - document: What to print.
    ///   - paper: The paper, orientation and margins.
    ///   - attributes: The PDF's document properties.
    ///   - progress: Called on the main actor after each block is measured and each page is drawn; `nil` for none. Reports never go
    ///     backwards (see `PrintProgress`).
    /// - Returns: The PDF bytes and the `PrintReport`.
    /// - Throws: `CancellationError` when cancelled; otherwise the errors of ``export(_:paper:attributes:)``.
    @MainActor
    public func export(
        _ document: PrintDocument, paper: PaperSize, attributes: PDFAttributes = PDFAttributes(),
        progress: (@MainActor (PrintProgress) -> Void)?
    ) async throws -> PrintedDocument {
        try validate(document, paper: paper)
        try Task.checkCancellation()
        let measuring = SwiftUIPrintMeasuring(style: style)
        let paginator = Paginator(measuring: measuring, options: options)
        var forward: (@Sendable (PrintProgress) -> Void)?
        if let progress {
            forward = { value in MainActor.assumeIsolated { progress(value) } }
        }
        var plan = try await paginator.paginate(document, on: paper, progress: forward)
        var printable = document
        let dropped = plan.report.blocksWithDroppedColumns
        if notesDroppedColumns, !dropped.isEmpty {
            // As in the synchronous export. Not reported again: the progress already says every block was planned.
            printable = Self.addingDroppedColumnNotes(to: document, dropped: dropped)
            plan = try await paginator.paginate(printable, on: paper, progress: nil)
        }
        guard !plan.pages.isEmpty else { throw PrintError.emptyDocument }
        let blockCount = plan.report.blocks.count
        func report(done: Int) {
            progress?(PrintProgress(
                phase: .rendering, blocksPlanned: blockCount, blockCount: blockCount, pagesDone: done, pageCount: plan.pages.count))
        }
        report(done: 0)
        let canvas = try PDFCanvas(paper: paper, attributes: attributes, document: printable)
        for (index, page) in plan.pages.enumerated() {
            try canvas.draw(page, of: plan, document: printable, paper: paper, style: style, options: options, measuring: measuring)
            report(done: index + 1)
            try Task.checkCancellation()
            await Task.yield()
            try Task.checkCancellation()
        }
        let data = canvas.finish()
        try Self.verify(data, pageCount: plan.pages.count, paper: paper)
        return PrintedDocument(data: data, report: plan.report)
    }

    @MainActor
    private func validate(_ document: PrintDocument, paper: PaperSize) throws {
        guard style.isUsable else {
            throw PrintError.invalidOptions("the style needs finite, positive sizes and a key column fraction above 0 and at most 1")
        }
        guard paper.isUsable else {
            throw PrintError.invalidPaper("\(paper.name) leaves no content area (\(paper.contentWidth) x \(paper.contentHeight) pt)")
        }
        if style.showsPageFurniture {
            let needed = style.minimumFurnitureMargin
            guard paper.margins.top >= needed, paper.margins.bottom >= needed else {
                throw PrintError.invalidPaper(
                    "the top and bottom margins must be at least \(needed) pt to hold the page header and footer; set showsPageFurniture to false for less")
            }
        }
        try Self.validatePayloads(document)
    }

    /// The document with a note block after each table that lost columns, naming them.
    private static func addingDroppedColumnNotes(to document: PrintDocument, dropped: [BlockReport]) -> PrintDocument {
        let lost = Dictionary(dropped.map { ($0.blockID, $0.droppedColumns) }, uniquingKeysWith: { first, _ in first })
        func note(for id: String) -> PrintBlock? {
            guard let columns = lost[id], !columns.isEmpty else { return nil }
            let text = "Not shown at this paper size: \(columns.joined(separator: ", ")). Use a wider page or landscape to print them."
            return .callout(PrintCallout(id: "\(id)#dropped-columns", text: text, severity: .note))
        }
        /// A table, or a card grid drawn as a table, followed by its note; a group's members get theirs inside the group.
        func noted(_ block: PrintBlock) -> [PrintBlock] {
            switch block {
            case .table(let table):
                return [block] + (note(for: table.id).map { [$0] } ?? [])
            case .cardGrid(let grid):
                return [block] + (note(for: grid.id).map { [$0] } ?? [])
            case .group(var group):
                group.blocks = group.blocks.flatMap(noted)
                return [.group(group)]
            default:
                return [block]
            }
        }
        var result = document
        result.sections = document.sections.map { section in
            var copy = section
            copy.blocks = section.blocks.flatMap(noted)
            return copy
        }
        return result
    }

    private static func validatePayloads(_ document: PrintDocument) throws {
        for section in document.sections {
            let members = section.blocks.flatMap { block -> [PrintBlock] in
                if case .group(let group) = block { return group.flattened }
                return [block]
            }
            for case .fixedPage(let page) in members {
                guard let payload = page.payload as? PrintViewPayload else {
                    throw PrintError.renderFailed("fixed page '\(page.id)' does not carry a PrintViewPayload")
                }
                guard payload.segmentCount > 0 else {
                    throw PrintError.renderFailed("fixed page '\(page.id)' has no content")
                }
            }
        }
    }

    fileprivate static func auxiliaryInfo(_ attributes: PDFAttributes, document: PrintDocument) -> CFDictionary {
        var info: [CFString: Any] = [:]
        let title = attributes.title ?? document.title
        if !title.isEmpty { info[kCGPDFContextTitle] = title }
        if let subject = attributes.subject { info[kCGPDFContextSubject] = subject }
        if let author = attributes.author { info[kCGPDFContextAuthor] = author }
        if let creator = attributes.creator { info[kCGPDFContextCreator] = creator }
        if !attributes.keywords.isEmpty { info[kCGPDFContextKeywords] = attributes.keywords }
        return info as CFDictionary
    }

    /// Reads the bytes back: a file that is not a PDF with exactly the planned pages, at the paper's size, is a failure.
    private static func verify(_ data: Data, pageCount: Int, paper: PaperSize) throws {
        guard !data.isEmpty, let provider = CGDataProvider(data: data as CFData), let pdf = CGPDFDocument(provider) else {
            throw PrintError.renderFailed("the output is not a readable PDF")
        }
        guard pdf.numberOfPages == pageCount else {
            throw PrintError.renderFailed("the PDF has \(pdf.numberOfPages) pages, the plan has \(pageCount)")
        }
        guard let first = pdf.page(at: 1) else { throw PrintError.renderFailed("the PDF has no first page") }
        let box = first.getBoxRect(.mediaBox)
        guard abs(box.width - paper.pageWidth) < 0.5, abs(box.height - paper.pageHeight) < 0.5 else {
            throw PrintError.renderFailed("the media box is \(box.width) x \(box.height), not \(paper.pageWidth) x \(paper.pageHeight)")
        }
    }
}
/// One PDF being drawn a page at a time into memory.
@MainActor
private final class PDFCanvas {
    private let data = NSMutableData()
    private let context: CGContext
    private var mediaBox: CGRect
    private let pageInfo: CFDictionary

    init(paper: PaperSize, attributes: PDFAttributes, document: PrintDocument) throws {
        var box = CGRect(x: 0, y: 0, width: paper.pageWidth, height: paper.pageHeight)
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw PrintError.renderFailed("no data consumer for the PDF")
        }
        guard let context = CGContext(consumer: consumer, mediaBox: &box, PDFExporter.auxiliaryInfo(attributes, document: document))
        else {
            throw PrintError.renderFailed("no PDF context for a \(paper.pageWidth) x \(paper.pageHeight) pt page")
        }
        self.context = context
        self.pageInfo = [kCGPDFContextMediaBox: NSData(bytes: &box, length: MemoryLayout<CGRect>.size)] as CFDictionary
        self.mediaBox = box
    }

    func draw(
        _ page: PrintPage, of plan: PrintPlan, document: PrintDocument, paper: PaperSize, style: PrintStyle,
        options: PaginationOptions, measuring: SwiftUIPrintMeasuring
    ) throws {
        let view = PrintPageView(
            page: page, pageCount: plan.pages.count, document: document, paper: paper, style: style,
            blockSpacing: options.blockSpacing, measuring: measuring)
        let renderer = ImageRenderer(content: view)
        var drawn = false
        let height = mediaBox.height
        context.beginPDFPage(pageInfo)
        renderer.render { size, render in
            drawn = true
            context.saveGState()
            context.translateBy(x: 0, y: height - size.height)
            render(context)
            context.restoreGState()
        }
        context.endPDFPage()
        guard drawn else { throw PrintError.renderFailed("page \(page.number) was not drawn") }
    }

    func finish() -> Data {
        context.closePDF()
        return data as Data
    }
}
#endif
