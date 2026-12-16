import Foundation
import Testing
@testable import SwiftPrintKit

/// The root suite. Everything nests under it.
@Suite("SwiftPrintKit")
struct AllTests {}

/// A seeded SplitMix64 generator. Every stochastic test draws from it, never from system randomness, so a failure
/// reproduces from its seed alone.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

enum Fixtures {
    /// Every paper configuration the spec names: Letter, A4, A5 and Tabloid, portrait and landscape.
    static let papers: [PaperSize] = {
        let bases: [PaperSize] = [.usLetter, .a4, .a5, .tabloid]
        return bases.flatMap { [$0.portrait(), $0.landscape()] }
    }()

    /// One section with no title, so only the blocks decide where things go.
    static func document(_ blocks: PrintBlock...) -> PrintDocument {
        PrintDocument(title: "Test", sections: [PrintSection(id: "s", title: "", blocks: blocks)])
    }

    static func rows(_ count: Int, columns: Int) -> [[String]] {
        (0..<count).map { row in (0..<columns).map { "r\(row)c\($0)" } }
    }

    /// A table of `columnCount` columns, each 100 points wide. Column 0 is required; the rest have strictly falling
    /// priority, so the drop order is unambiguous: C5, then C4, and so on.
    static func table(_ id: String, rows rowCount: Int, columns columnCount: Int = 4) -> PrintBlock {
        let columns = (0..<columnCount).map { index in
            PrintColumn(
                title: "C\(index)", priority: index == 0 ? .required : ColumnPriority(100 - index * 10), widthHint: 100)
        }
        return .table(PrintTable(id: id, columns: columns, rows: rows(rowCount, columns: columnCount)))
    }

    static func paginator(_ measuring: FixedPrintMeasuring = FixedPrintMeasuring(), options: PaginationOptions = PaginationOptions())
        -> Paginator
    {
        Paginator(measuring: measuring, options: options)
    }

    /// The failure a closure throws, or `nil`.
    static func failure(_ body: () throws -> PrintPlan) -> PrintError? {
        do {
            _ = try body()
            return nil
        } catch let error as PrintError {
            return error
        } catch {
            return nil
        }
    }

    static func placements(_ plan: PrintPlan, block id: String) -> [PrintPlacement] {
        plan.pages.flatMap(\.placements).filter { $0.blockID == id }
    }

    /// The floor scale under the default options: 8 / 11.
    static let floorScale = 8.0 / 11.0
}
