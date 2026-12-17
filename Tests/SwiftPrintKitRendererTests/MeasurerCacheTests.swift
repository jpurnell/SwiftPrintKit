#if canImport(SwiftUI) && canImport(PDFKit)
import Foundation
import SwiftPrintKit
import SwiftPrintKitRenderer
import Testing

extension RendererTests {
    @MainActor @Suite("The measurer's column cache")
    struct MeasurerCacheTests {
        private static func table() -> PrintTable {
            let columns = [
                PrintColumn(title: "Package", priority: .required), PrintColumn(title: "Status", priority: .required),
                PrintColumn(title: "Gate", priority: ColumnPriority(30)), PrintColumn(title: "Platforms", priority: .low),
            ]
            let rows = (0..<40).map { ["Package\($0)", "Shipped", "\($0 % 12) of 12 checks", String(repeating: "macOS, iOS ", count: 1 + $0 % 4)] }
            return PrintTable(id: "t", columns: columns, rows: rows)
        }

        @Test("A table that lost a column measures exactly as it would on a measurer that never saw the full table")
        func reducedTableMatchesFresh() {
            let full = Self.table()
            let reduced = Paginator.reducedForTesting(full, dropping: [3])
            let warm = SwiftUIPrintMeasuring()
            _ = warm.measure(.table(full), part: .whole, width: 400)
            let fresh = SwiftUIPrintMeasuring()
            for part in [BlockPart.whole, .header, .element(0), .element(17), .element(39)] {
                let cached = warm.measure(.table(reduced), part: part, width: 400)
                let alone = fresh.measure(.table(reduced), part: part, width: 400)
                #expect(cached == alone, "\(part)")
            }
        }

        @Test("Two columns with one title are never confused")
        func duplicateTitles() {
            let columns = [PrintColumn(title: "Value", priority: .required), PrintColumn(title: "Value", priority: .low)]
            let table = PrintTable(id: "d", columns: columns, rows: [["a", String(repeating: "wide ", count: 12)]])
            let measured = SwiftUIPrintMeasuring().measure(.table(table), part: .whole, width: 100)
            let again = SwiftUIPrintMeasuring()
            _ = again.measure(.table(table), part: .whole, width: 100)
            #expect(again.measure(.table(table), part: .whole, width: 100) == measured)
            #expect(measured.width > 100, "the wide column keeps its own width: \(measured.width)")
        }
    }
}

extension Paginator {
    /// The table without the columns at `indices`, as the paginator's reflow makes it.
    fileprivate static func reducedForTesting(_ table: PrintTable, dropping indices: Set<Int>) -> PrintTable {
        let keep = table.columns.indices.filter { !indices.contains($0) }
        return PrintTable(id: table.id, columns: keep.map { table.columns[$0] }, rows: table.rows.map { row in keep.map { row[$0] } })
    }
}
#endif
