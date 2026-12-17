#if canImport(SwiftUI) && canImport(PDFKit)
import Foundation
import PDFKit
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftUI
import Testing

/// Counts how often the main actor gets a turn while something else is busy.
@MainActor
private final class Ticker {
    private(set) var ticks = 0
    private var task: Task<Void, Never>?

    func start() {
        task = Task { await self.run() }
    }

    private func run() async {
        while !Task.isCancelled {
            ticks += 1
            await Task.yield()
        }
    }

    func stop() { task?.cancel() }
}

@MainActor
private final class Handle {
    var task: Task<PrintedDocument, any Error>?
}

@MainActor
private final class Progress {
    var reports: [PrintProgress] = []
}

extension Result {
    fileprivate var isSuccess: Bool { if case .success = self { true } else { false } }
}

extension RendererTests {
    @MainActor @Suite("An export that yields")
    struct AsyncExportTests {
        /// Several pages: a table, a callout and prose, on Letter.
        static func document() -> PrintDocument {
            Samples.document(
                Samples.table(id: "t", rows: 90),
                .callout(PrintCallout(id: "n", text: "Quarterly figures are provisional.")),
                .paragraphs(PrintParagraphs(id: "p", paragraphs: (0..<12).map { "Paragraph \($0): " + String(repeating: "words and more words ", count: 30) })))
        }

        @Test("The async export equals the synchronous one: same report, same text")
        func matchesSync() async throws {
            let document = Self.document()
            let expected = try PDFExporter().export(document, paper: .usLetter)
            let actual = try await PDFExporter().export(document, paper: .usLetter, progress: nil)
            #expect(actual.report == expected.report)
            #expect(actual.pageCount == expected.pageCount)
            #expect(try ReadBack(actual.data).allText == ReadBack(expected.data).allText)
            #expect(actual.pageCount >= 3)
        }

        @Test("A long paragraph exports the same asynchronously")
        func longParagraphMatchesSync() async throws {
            let (text, _) = LongParagraphTests.prose(characters: 6_000, seed: 0xA5)
            let document = Samples.bare(.paragraphs(PrintParagraphs(id: "p", paragraphs: [text])))
            let expected = try PDFExporter().export(document, paper: .a5)
            let actual = try await PDFExporter().export(document, paper: .a5, progress: nil)
            #expect(actual.report == expected.report)
            #expect(try ReadBack(actual.data).allText == ReadBack(expected.data).allText)
        }

        @Test("Progress never goes backwards, passes through both phases and ends with pages done equal to pages")
        func progressIsMonotonic() async throws {
            let recorder = Progress()
            let printed = try await PDFExporter().export(Self.document(), paper: .usLetter) { recorder.reports.append($0) }
            let reports = recorder.reports
            #expect(!reports.isEmpty)
            #expect(reports.contains { $0.phase == .planning })
            #expect(reports.contains { $0.phase == .rendering })
            for (earlier, later) in zip(reports, reports.dropFirst()) {
                #expect(later.fraction >= earlier.fraction, "\(earlier) then \(later)")
                if later.phase == earlier.phase { #expect(later.pagesDone >= earlier.pagesDone) }
                #expect(later.blocksPlanned >= earlier.blocksPlanned)
            }
            let last = try #require(reports.last)
            #expect(last.phase == .rendering)
            #expect(last.pagesDone == printed.pageCount)
            #expect(last.pageCount == printed.pageCount)
            #expect(last.fraction == 1)
            #expect(reports.filter { $0.phase == .rendering }.count >= printed.pageCount)
        }

        @Test("Cancelling mid-draw throws CancellationError and returns no bytes")
        func cancelMidDraw() async {
            let recorder = Progress()
            let handle = Handle()
            let task = Task { @MainActor in
                try await PDFExporter().export(Self.document(), paper: .usLetter) { report in
                    recorder.reports.append(report)
                    if report.phase == .rendering, report.pagesDone == 2 { handle.task?.cancel() }
                }
            }
            handle.task = task
            switch await task.result {
            case .success: Issue.record("a cancelled export returned a document")
            case .failure(let error): #expect(error is CancellationError)
            }
            let last = recorder.reports.last
            #expect(last.map { $0.pagesDone < ($0.pageCount ?? 0) } == true, "it stopped before the last page: \(String(describing: last))")
        }

        @Test("Cancelling mid-plan throws CancellationError")
        func cancelMidPlan() async {
            let handle = Handle()
            let task = Task { @MainActor in
                try await PDFExporter().export(Self.document(), paper: .usLetter) { report in
                    if report.phase == .planning, report.blocksPlanned == 2 { handle.task?.cancel() }
                }
            }
            handle.task = task
            switch await task.result {
            case .success: Issue.record("a cancelled export returned a document")
            case .failure(let error): #expect(error is CancellationError)
            }
        }

        @Test("A task cancelled before it starts never returns a document")
        func cancelledBeforeStart() async {
            let task = Task { @MainActor in try await PDFExporter().export(Self.document(), paper: .usLetter, progress: nil) }
            task.cancel()
            let result = await task.result
            if case .failure(let error) = result { #expect(error is CancellationError) } else { Issue.record("a cancelled export returned a document") }
            #expect(!result.isSuccess)
        }

        @Test("The main actor keeps running during the async export and is starved by the synchronous one")
        func responsiveness() async throws {
            let document = Self.document()

            let starved = Ticker()
            starved.start()
            let sync = try PDFExporter().export(document, paper: .usLetter)  // no suspension: the ticker cannot run
            #expect(starved.ticks == 0, "the synchronous export holds the main actor throughout")
            starved.stop()

            let responsive = Ticker()
            responsive.start()
            let async = try await PDFExporter().export(document, paper: .usLetter, progress: nil)
            responsive.stop()
            #expect(async.pageCount == sync.pageCount)
            // At least one turn per page; the margin over that is generous (blocks add more).
            #expect(responsive.ticks >= async.pageCount, "ticks \(responsive.ticks) over \(async.pageCount) pages")
        }
    }
}
#endif
