import Foundation
import SwiftDeterminism
import Testing
@testable import SwiftPrintKit

extension AllTests {
    /// The page boundaries of the 3,000 and 20,000 character fixtures as v0.9.1 planned them, recorded before the planner was made
    /// cheaper. A faster planner must cut the text in exactly the same places: these are the upper bounds of each chunk's
    /// `textRange` (-1 where the paragraph was not split), in page order.
    @Suite("Plan regression against v0.9.1")
    struct PlanRegressionTests {
        struct Case: Sendable, CustomTestStringConvertible {
            let length: Int
            let paper: PaperSize
            let ends: [Int]
            var testDescription: String { "\(length) characters on \(paper.name) \(paper.orientation.rawValue)" }
        }

        static let cases: [Case] = [
            Case(length: 3_000, paper: PaperSize.a5.portrait(), ends: [2054, 3000]),
            Case(length: 3_000, paper: .usLetter, ends: [-1]),
            Case(length: 3_000, paper: PaperSize.a3.portrait(), ends: [-1]),
            Case(length: 3_000, paper: PaperSize.a5.landscape(), ends: [2054, 3000]),
            Case(length: 20_000, paper: PaperSize.a5.portrait(),
                 ends: [2065, 4049, 6066, 8089, 10093, 12102, 14123, 16164, 18173, 20000]),
            Case(length: 20_000, paper: .usLetter, ends: [4521, 9003, 13499, 17903, 20000]),
            Case(length: 20_000, paper: PaperSize.a3.portrait(), ends: [10093, 20000]),
            Case(length: 20_000, paper: PaperSize.a5.landscape(),
                 ends: [2065, 4049, 6008, 7983, 9927, 11898, 13868, 15865, 17843, 19746, 20000]),
        ]

        @Test("The synchronous plan cuts the fixtures where v0.9.1 did", arguments: cases)
        func boundaries(_ fixture: Case) throws {
            var rng = SplitMix64(seed: 0x5917_2026 &+ UInt64(fixture.length))
            let text = SplitSupport.prose(characters: fixture.length, &rng)
            let plan = try Fixtures.paginator().paginate(SplitSupport.page(text), on: fixture.paper)
            #expect(SplitSupport.chunks(plan).map { $0.textRange?.upperBound ?? -1 } == fixture.ends)
            #expect(plan.pages.count == fixture.ends.count)
        }
    }
}
