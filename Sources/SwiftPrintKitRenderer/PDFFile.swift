#if canImport(SwiftUI)
import Foundation
import SwiftPrintKit
import SwiftUI
import UniformTypeIdentifiers

/// A PDF ready for a share sheet, `ShareLink` or `fileExporter`.
///
/// This replaces the `PDFDocument: Transferable` extension the idea comes from, which turned a failure into an empty `Data`
/// that a share sheet then happily sent. Here a file that is empty or is not a PDF **throws** when the system asks for it.
///
/// Hand it to `ShareLink(item:preview:)` or `fileExporter`.
///
/// ```swift
/// import SwiftPrintKitRenderer
///
/// let file = PDFFile(data: Data("%PDF-1.4".utf8), fileName: "Report.pdf")
/// let bytes = try file.validatedData()
/// print(bytes.count)
/// ```
public struct PDFFile: Transferable, Sendable {
    /// The PDF bytes.
    public let data: Data
    /// The file name offered to the receiver, with its extension.
    public let fileName: String

    /// Wraps an export.
    public init(_ printed: PrintedDocument, fileName: String) {
        self.init(data: printed.data, fileName: fileName)
    }

    /// Wraps bytes. They are checked when the file is requested, not here.
    public init(data: Data, fileName: String) {
        self.data = data
        self.fileName = fileName
    }

    /// The bytes, or a thrown `renderFailed` if they are empty or are not a PDF.
    public func validatedData() throws -> Data {
        guard !data.isEmpty else { throw PrintError.renderFailed("the PDF is empty") }
        guard data.starts(with: Array("%PDF-".utf8)) else { throw PrintError.renderFailed("the data is not a PDF") }
        return data
    }

    /// A file for receivers that want one (written to a temporary folder only when asked) and the bytes for those that do not.
    public static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            let validated = try item.validatedData()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(item.fileName.isEmpty ? "Document.pdf" : item.fileName)
            try validated.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
        DataRepresentation(exportedContentType: .pdf) { item in
            try item.validatedData()
        }
    }
}
#endif
