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
    ///   - options: Pagination options. `nil` uses the defaults with the nominal type size set to the style's body size, so
    ///     the legibility floor is taken against the type the page actually uses.
    ///   - notesDroppedColumns: Whether to print a note under a table that lost columns.
    public init(style: PrintStyle = .standard, options: PaginationOptions? = nil, notesDroppedColumns: Bool = true) {
        self.style = style
        self.options = options ?? PaginationOptions(nominalTypeSize: style.bodySize)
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
        let data = try draw(plan, document: printable, paper: paper, attributes: attributes, measuring: measuring)
        try Self.verify(data, pageCount: plan.pages.count, paper: paper)
        return PrintedDocument(data: data, report: plan.report)
    }

    /// The document with a note block after each table that lost columns, naming them.
    private static func addingDroppedColumnNotes(to document: PrintDocument, dropped: [BlockReport]) -> PrintDocument {
        let lost = Dictionary(dropped.map { ($0.blockID, $0.droppedColumns) }, uniquingKeysWith: { first, _ in first })
        var result = document
        result.sections = document.sections.map { section in
            var copy = section
            copy.blocks = section.blocks.flatMap { block -> [PrintBlock] in
                guard case .table(let table) = block, let columns = lost[table.id], !columns.isEmpty else { return [block] }
                let text = "Not shown at this paper size: \(columns.joined(separator: ", ")). Use a wider page or landscape to print them."
                return [block, .callout(PrintCallout(id: "\(table.id)#dropped-columns", text: text, severity: .note))]
            }
            return copy
        }
        return result
    }

    private static func validatePayloads(_ document: PrintDocument) throws {
        for section in document.sections {
            for case .fixedPage(let page) in section.blocks {
                guard let payload = page.payload as? PrintViewPayload else {
                    throw PrintError.renderFailed("fixed page '\(page.id)' does not carry a PrintViewPayload")
                }
                guard payload.segmentCount > 0 else {
                    throw PrintError.renderFailed("fixed page '\(page.id)' has no content")
                }
            }
        }
    }

    @MainActor
    private func draw(
        _ plan: PrintPlan, document: PrintDocument, paper: PaperSize, attributes: PDFAttributes,
        measuring: SwiftUIPrintMeasuring
    ) throws -> Data {
        let data = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: paper.pageWidth, height: paper.pageHeight)
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else {
            throw PrintError.renderFailed("no data consumer for the PDF")
        }
        guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, Self.auxiliaryInfo(attributes, document: document))
        else {
            throw PrintError.renderFailed("no PDF context for a \(paper.pageWidth) x \(paper.pageHeight) pt page")
        }
        let pageInfo = [kCGPDFContextMediaBox: NSData(bytes: &mediaBox, length: MemoryLayout<CGRect>.size)] as CFDictionary
        for page in plan.pages {
            let view = PrintPageView(
                page: page, pageCount: plan.pages.count, document: document, paper: paper, style: style,
                blockSpacing: options.blockSpacing, measuring: measuring)
            let renderer = ImageRenderer(content: view)
            var drawn = false
            context.beginPDFPage(pageInfo)
            renderer.render { size, render in
                drawn = true
                context.saveGState()
                context.translateBy(x: 0, y: mediaBox.height - size.height)
                render(context)
                context.restoreGState()
            }
            context.endPDFPage()
            guard drawn else { throw PrintError.renderFailed("page \(page.number) was not drawn") }
        }
        context.closePDF()
        return data as Data
    }

    private static func auxiliaryInfo(_ attributes: PDFAttributes, document: PrintDocument) -> CFDictionary {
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
#endif
