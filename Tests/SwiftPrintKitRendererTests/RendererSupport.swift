#if canImport(SwiftUI) && canImport(PDFKit)
import CoreGraphics
import Foundation
import PDFKit
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftUI
import Testing

/// The root suite of the renderer's tests. Everything nests under it; all of it runs on the main actor, because rendering does.
@MainActor
@Suite("SwiftPrintKitRenderer", .serialized)
struct RendererTests {}

enum Samples {
    /// Every paper the spec names: Letter, A4, A5 and Tabloid, portrait and landscape.
    static let papers: [PaperSize] = {
        let bases: [PaperSize] = [.usLetter, .a4, .a5, .tabloid]
        return bases.flatMap { [$0.portrait(), $0.landscape()] }
    }()

    static func label(_ paper: PaperSize) -> String { "\(paper.name) \(paper.orientation.rawValue)" }

    /// A token that appears once in a document and is not a substring of any other: `Zq` + four digits + `Qz`.
    static func token(_ number: Int) -> String {
        let digits = String(number)
        return "Zq" + String(repeating: "0", count: max(0, 4 - digits.count)) + digits + "Qz"
    }

    static func table(
        id: String, rows: Int, header: String = "Package name", first start: Int = 0
    ) -> PrintBlock {
        let columns = [
            PrintColumn(title: header, priority: .required),
            PrintColumn(title: "Layer", priority: .normal),
            PrintColumn(title: "Status", priority: .normal),
            PrintColumn(title: "Pass rate", priority: .low),
            PrintColumn(title: "Evidence notes for the reader", priority: .low),
        ]
        let statuses = ["Shipped", "Maturing", "Building", "Planned"]
        let body = (0..<rows).map { row -> [String] in
            [
                token(start + row), "Layer \(row % 5)", statuses[row % statuses.count], "\(90 + row % 10)%",
                "Checked against the corpus on every run, with the result kept for the next one.",
            ]
        }
        return .table(PrintTable(id: id, columns: columns, rows: body))
    }

    static func document(_ blocks: PrintBlock..., title: String = "Portfolio report", subtitle: String = "Scanned Dec 16, 2026") -> PrintDocument {
        PrintDocument(title: title, subtitle: subtitle, sections: [PrintSection(id: "main", title: "Packages", blocks: blocks)])
    }

    /// A document whose one section has no heading, so a block that fills a page is not asked to share it with one.
    static func bare(_ blocks: PrintBlock..., title: String = "Bare") -> PrintDocument {
        PrintDocument(title: title, subtitle: "", sections: [PrintSection(id: "main", title: "", blocks: blocks)])
    }

    /// A fixed page of one fixed-size block of text. The words are real text so the PDF can be searched.
    static func fixedPage(id: String, width: Double, height: Double, word: String) -> PrintFixedPage {
        .swiftUI(id: id, PrintViewPayload {
            VStack(spacing: 0) {
                Text(word).font(.system(size: 12)).foregroundStyle(.black)
                Spacer(minLength: 0)
            }
            .frame(width: width, height: height, alignment: .top)
        })
    }
}

/// The PDF read back.
struct ReadBack {
    let pdf: PDFDocument
    let data: Data

    init(_ data: Data) throws {
        self.data = data
        self.pdf = try #require(PDFDocument(data: data), "the export is not a readable PDF")
    }

    var pageCount: Int { pdf.pageCount }

    func page(_ index: Int) throws -> PDFPage { try #require(pdf.page(at: index)) }

    func text(of index: Int) throws -> String { try page(index).string ?? "" }

    /// Every page's text, in order.
    var allText: String {
        (0..<pdf.pageCount).map { pdf.page(at: $0)?.string ?? "" }.joined(separator: "\n")
    }

    /// How many times `needle` occurs in the text of the whole PDF.
    func occurrences(of needle: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return allText.components(separatedBy: needle).count - 1
    }

    /// The bounds of the text on a page, in PDF points with the origin at the bottom left.
    func textBounds(of index: Int) throws -> CGRect {
        let page = try page(index)
        return page.selection(for: page.bounds(for: .mediaBox))?.bounds(for: page) ?? .zero
    }
}

/// How many image XObjects a PDF holds, looking inside forms. A vector PDF has none.
func imageCount(in data: Data) -> Int {
    guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider) else { return -1 }
    func images(in resources: CGPDFDictionaryRef, depth: Int) -> Int {
        guard depth < 8 else { return 0 }
        var objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return 0 }
        var found = 0
        CGPDFDictionaryApplyBlock(
            objects,
            { _, object, _ in
                var stream: CGPDFStreamRef?
                guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
                    let dictionary = CGPDFStreamGetDictionary(stream)
                else { return true }
                var subtype: UnsafePointer<CChar>?
                guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return true }
                if String(cString: subtype) == "Image" {
                    found += 1
                } else {
                    var nested: CGPDFDictionaryRef?
                    if CGPDFDictionaryGetDictionary(dictionary, "Resources", &nested), let nested {
                        found += images(in: nested, depth: depth + 1)
                    }
                }
                return true
            }, nil)
        return found
    }
    guard document.numberOfPages > 0 else { return 0 }
    var total = 0
    for index in 1...document.numberOfPages {
        guard let page = document.page(at: index), let dictionary = page.dictionary else { continue }
        var resources: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(dictionary, "Resources", &resources), let resources {
            total += images(in: resources, depth: 0)
        }
    }
    return total
}

/// A page drawn to a bitmap with CoreGraphics only: the grey value (0 black, 255 white) of every pixel, at 1 pixel per point.
struct Bitmap {
    let width: Int
    let height: Int
    let grey: [UInt8]

    /// Draws page `index` (from 1) of a PDF.
    init?(pdf data: Data, page index: Int) {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
            let page = document.page(at: index)
        else { return nil }
        let box = page.getBoxRect(.mediaBox)
        let width = Int(box.width.rounded(.up))
        let height = Int(box.height.rounded(.up))
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.setFillColor(gray: 0.5, alpha: 1)  // an undrawn pixel stays mid grey, so "white" proves the page painted it
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.drawPDFPage(page)
            return true
        }
        guard drew else { return nil }
        self.width = width
        self.height = height
        self.grey = pixels
    }

    /// The grey at a point measured from the top left.
    func pixel(x: Int, y: Int) -> UInt8 {
        guard x >= 0, x < width, y >= 0, y < height else { return 0 }
        return grey[y * width + x]
    }
}

func report(_ printed: PrintedDocument, block id: String) -> BlockReport? {
    printed.report.blocks.first { $0.blockID == id }
}
#endif
