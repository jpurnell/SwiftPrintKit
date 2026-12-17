import Foundation
import SwiftDeterminism
import Testing
@testable import SwiftPrintKit

/// Measures with the fixed rules and, at every call, samples a counter that a main-actor task bumps each time the exporter
/// lets it run. A counter that moves between two measurements proves the planner suspended between them.
@MainActor
final class TickingMeasuring: PrintMeasuring {
    private let inner = FixedPrintMeasuring()
    private(set) var ticks = 0
    private(set) var samples: [Int] = []
    private(set) var calls = 0
    /// Called with the number of calls so far, on every call; a test uses it to cancel at a chosen point.
    var onCall: (@MainActor (Int) -> Void)?

    func startTicker() -> Task<Void, Never> {
        Task { await self.tick() }
    }

    private func tick() async {
        while !Task.isCancelled {
            ticks += 1
            await Task.yield()
        }
    }

    /// How many distinct counter values the measurements saw: each is a place where other main-actor work got a turn.
    var suspensionPoints: Int { Set(samples).count - 1 }

    nonisolated func measure(_ block: PrintBlock, part: BlockPart, width: Double) -> PrintSize {
        MainActor.assumeIsolated {
            calls += 1
            samples.append(ticks)
            onCall?(calls)
            return inner.measure(block, part: part, width: width)
        }
    }
}

enum AsyncFixtures {
    /// Thirty callouts, each tall enough that a Letter page holds a handful: several pages, many blocks.
    static func manyBlocks() -> PrintDocument {
        let blocks = (0..<30).map { index -> PrintBlock in
            .callout(PrintCallout(id: "c\(index)", text: String(repeating: "A line of the note. ", count: 20)))
        }
        return PrintDocument(title: "Many", sections: [PrintSection(id: "s", title: "", blocks: blocks)])
    }

    static func longParagraph(characters: Int) -> PrintDocument {
        var rng = SplitMix64(seed: 0x5917_2026 &+ UInt64(characters))
        return SplitSupport.page(SplitSupport.prose(characters: characters, &rng))
    }

    static func wasCancelled<T>(_ result: Result<T, any Error>) -> Bool {
        if case .failure(let error) = result { return error is CancellationError }
        return false
    }

    static func collect(_ stream: AsyncStream<PrintProgress>) async -> [PrintProgress] {
        var all: [PrintProgress] = []
        for await value in stream { all.append(value) }
        return all
    }
}

extension AllTests {
    @MainActor
    @Suite("Async pagination")
    struct AsyncPaginationTests {
        @Test("The async plan equals the synchronous plan",
              arguments: [PaperSize.a5.portrait(), .usLetter, PaperSize.a3.portrait()])
        func matchesSync(paper: PaperSize) async throws {
            let documents = [AsyncFixtures.manyBlocks(), AsyncFixtures.longParagraph(characters: 3_000),
                             AsyncFixtures.longParagraph(characters: 20_000)]
            for document in documents {
                let paginator = Fixtures.paginator()
                let expected = try paginator.paginate(document, on: paper)
                let actual = try await paginator.paginate(document, on: paper, progress: nil)
                #expect(actual == expected)
            }
        }

        @Test("The async plan validates like the synchronous one")
        func throwsLikeSync() async {
            let empty = PrintDocument(title: "Empty", sections: [])
            do {
                _ = try await Fixtures.paginator().paginate(empty, on: .usLetter, progress: nil)
                Issue.record("an empty document was planned")
            } catch {
                #expect(error as? PrintError == .emptyDocument)
            }
        }

        @Test("It suspends at least once per page, so other main-actor work interleaves")
        func suspends() async throws {
            let measuring = TickingMeasuring()
            let ticker = measuring.startTicker()
            defer { ticker.cancel() }
            let plan = try await Fixtures.paginator(measuring).paginate(AsyncFixtures.manyBlocks(), on: .usLetter, progress: nil)
            #expect(plan.pages.count >= 3)
            #expect(measuring.suspensionPoints >= plan.pages.count)
            #expect(measuring.suspensionPoints >= 20, "most of the 30 blocks measured after a turn for others (the ticker may share a turn): \(measuring.suspensionPoints)")
        }

        @Test("A long paragraph suspends between chunks too")
        func suspendsBetweenChunks() async throws {
            let measuring = TickingMeasuring()
            let ticker = measuring.startTicker()
            defer { ticker.cancel() }
            let plan = try await Fixtures.paginator(measuring).paginate(
                AsyncFixtures.longParagraph(characters: 20_000), on: PaperSize.a5.portrait(), progress: nil)
            #expect(plan.pages.count >= 5)
            #expect(measuring.suspensionPoints >= plan.pages.count)
        }

        @Test("Progress never goes backwards and ends with every block planned")
        func progressIsMonotonic() async throws {
            let (stream, continuation) = AsyncStream.makeStream(of: PrintProgress.self)
            let document = AsyncFixtures.manyBlocks()
            let plan = try await Fixtures.paginator().paginate(document, on: .usLetter) { continuation.yield($0) }
            continuation.finish()
            let reports = await AsyncFixtures.collect(stream)
            #expect(reports.count >= 30)
            #expect(reports.allSatisfy { $0.phase == .planning })
            for (earlier, later) in zip(reports, reports.dropFirst()) {
                #expect(later.blocksPlanned >= earlier.blocksPlanned)
                #expect(later.fraction >= earlier.fraction)
            }
            let last = try #require(reports.last)
            #expect(last.blocksPlanned == last.blockCount)
            #expect(last.blockCount == 30)
            #expect(last.pagesDone == plan.pages.count)
            #expect(last.pageCount == plan.pages.count)
        }

        @Test("Cancelling mid-plan throws CancellationError and returns no plan")
        func cancelMidPlan() async {
            let measuring = TickingMeasuring()
            let task = Task { @MainActor in
                try await Fixtures.paginator(measuring).paginate(AsyncFixtures.manyBlocks(), on: .usLetter, progress: nil)
            }
            measuring.onCall = { count in if count == 5 { task.cancel() } }
            let result = await task.result
            switch result {
            case .success: Issue.record("a cancelled plan returned")
            case .failure(let error): #expect(error is CancellationError)
            }
            #expect(measuring.calls < 40, "it stopped soon after the cancel: \(measuring.calls) calls")
        }

        @Test("A task cancelled before it starts never plans")
        func cancelledBeforeStart() async {
            let measuring = TickingMeasuring()
            let task = Task { @MainActor in
                try await Fixtures.paginator(measuring).paginate(AsyncFixtures.manyBlocks(), on: .usLetter, progress: nil)
            }
            task.cancel()
            let result = await task.result
            #expect(AsyncFixtures.wasCancelled(result))
            #expect(measuring.calls == 0, "nothing was measured: \(measuring.calls)")
        }

        @Test("Cancelling while a long paragraph is cut stops the cutting")
        func cancelMidChunks() async {
            let measuring = TickingMeasuring()
            let task = Task { @MainActor in
                try await Fixtures.paginator(measuring).paginate(
                    AsyncFixtures.longParagraph(characters: 20_000), on: PaperSize.a5.portrait(), progress: nil)
            }
            measuring.onCall = { count in if count == 60 { task.cancel() } }
            #expect(AsyncFixtures.wasCancelled(await task.result))
            #expect(measuring.calls < 200, "the cutting stopped soon after the cancel: \(measuring.calls) calls")
        }
    }
}
