import Foundation
import Testing
@testable import SwiftPrintKit

/// A measurer whose table is `extra` points wider than the content width while all four columns are present, and comfortably
/// narrow once any column is gone. It stands in for the real measurer, which stretches columns to the content width and so
/// returns a width that differs from it only by rounding.
struct StretchingMeasuring: PrintMeasuring {
    var extra: Double
    var base = FixedPrintMeasuring()

    func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        guard case .table(let table) = block else { return base.measure(block, part: part, width: width) }
        let natural = base.measure(block, part: part, width: width)
        return PrintSize(width: table.columns.count == 4 ? width + extra : width * 0.5, height: natural.height)
    }
}

extension AllTests {
    @Suite("Column tolerance")
    struct ColumnToleranceTests {
        @Test("A table wider than the content width by rounding alone keeps every column, on every paper")
        func roundingKeepsColumns() throws {
            for paper in Fixtures.papers + [PaperSize.a3.landscape(), PaperSize.a4.landscape()] {
                for extra in [1e-13, 1e-12, 1e-10, 1e-7] {
                    let paginator = Fixtures.paginator(StretchingMeasuring(extra: extra))
                    let plan = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 3)), on: paper)
                    let report = try #require(plan.report.blocks.first)
                    #expect(report.droppedColumns.isEmpty, "\(paper.name) \(paper.orientation) lost a column to \(extra) pt")
                    #expect(report.scale == 1, "\(paper.name) \(paper.orientation) was scaled for \(extra) pt of rounding")
                    #expect(plan.pages[0].placements[0].visibleColumns == [0, 1, 2, 3])
                }
            }
        }

        @Test("A table that is really wider (half a point or more) still drops its lowest priority column, on every paper")
        func realOverflowStillDrops() throws {
            for paper in Fixtures.papers + [PaperSize.a3.landscape()] {
                for extra in [0.5, 1, 40] {
                    let paginator = Fixtures.paginator(StretchingMeasuring(extra: extra))
                    let plan = try paginator.paginate(Fixtures.document(Fixtures.table("t", rows: 3)), on: paper)
                    let report = try #require(plan.report.blocks.first)
                    #expect(report.droppedColumns == ["C3"], "\(paper.name) \(paper.orientation) with \(extra) pt over")
                }
            }
        }
    }
}
