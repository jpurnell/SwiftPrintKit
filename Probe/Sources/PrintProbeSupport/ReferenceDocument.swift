import Foundation
import SwiftPrintKit

/// The reference workload the probe measures: a stack-map-shaped report that comes to exactly twelve US Letter pages.
///
/// The shape is the one the dashboard prints: a summary, then layer tables of packages (name, layer, status as a word, version,
/// pass rate, notes), then a long gap list and its evidence paragraphs. It is deterministic: the same document every time.
public enum ReferenceDocument {
    /// The names the probe accepts for `--document`.
    public static let names = ["report-12-pages"]

    /// The default document, the one the budget is calibrated on.
    public static let defaultName = "report-12-pages"

    /// The number of pages the reference document comes to on US Letter portrait. The probe refuses a build that does not.
    public static let pageCount = 12

    /// The document called `name`, or `nil` for a name that is not in ``names``.
    public static func document(named name: String) -> PrintDocument? {
        name == defaultName ? report() : nil
    }

    private static let statuses = ["Shipped", "Maturing", "Building", "Planned"]

    static func report() -> PrintDocument {
        let columns = [
            PrintColumn(title: "Package", priority: .required),
            PrintColumn(title: "Layer", priority: .normal),
            PrintColumn(title: "Status", priority: .normal),
            PrintColumn(title: "Version", priority: .normal),
            PrintColumn(title: "Pass rate", priority: .low),
            PrintColumn(title: "Notes", priority: .low),
        ]
        func rows(_ count: Int, prefix: String) -> [[String]] {
            (0..<count).map { index in
                [
                    "\(prefix)-\(index)", "Layer \(index % 7)", statuses[index % statuses.count], "1.\(index % 9).\(index % 4)",
                    "\(80 + index % 20)%", "Checked against the corpus on every run; the result is kept for the next scan.",
                ]
            }
        }
        let evidence = (0..<40).map { index in
            "Gap \(index): the capability is needed by \(1 + index % 5) packages and is "
                + String(repeating: "described at some length in the evidence text so that it wraps across several lines. ", count: 3)
        }
        let sections = [
            PrintSection(
                id: "summary", title: "Needs attention",
                blocks: [
                    .callout(PrintCallout(id: "stale", text: "The last scan is two days old; counts may be stale.", severity: .warning)),
                    .keyValues(PrintKeyValues(
                        id: "counts",
                        pairs: (0..<8).map { PrintKeyValue(key: "Count \($0)", value: "\(100 + $0 * 7)") })),
                ]),
            PrintSection(
                id: "tools", title: "Layer 3: Tools",
                blocks: [.table(PrintTable(id: "tools-table", columns: columns, rows: rows(100, prefix: "tool")))]),
            PrintSection(
                id: "libraries", title: "Layer 2: Libraries",
                blocks: [.table(PrintTable(id: "libraries-table", columns: columns, rows: rows(95, prefix: "library")))]),
            PrintSection(id: "gaps", title: "Gaps", blocks: [.paragraphs(PrintParagraphs(id: "evidence", paragraphs: evidence))]),
        ]
        return PrintDocument(title: "Portfolio Stack Map", subtitle: "Scanned Dec 16, 2026", sections: sections)
    }
}
