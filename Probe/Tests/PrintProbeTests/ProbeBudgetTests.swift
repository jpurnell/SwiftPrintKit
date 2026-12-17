import Foundation
import PrintProbeSupport
import SwiftResourceMeter
import SwiftResourceMeterRunner
import Testing

#if os(macOS) || os(Linux)

private final class Anchor {}

private let mebibyte: UInt64 = 1 << 20
/// A declared budget and the document it is measured on.
struct Workload: Sendable, CustomTestStringConvertible {
    let budgetID: String
    let document: String
    let pages: Int
    let runDeltaLimit: UInt64
    let deltaLimit: UInt64
    var testDescription: String { budgetID }
}

let workloads = [
    Workload(budgetID: "printkit.report-12-pages", document: "report-12-pages", pages: ReferenceDocument.pageCount,
             runDeltaLimit: 60_000_000, deltaLimit: 60_000_000),
    Workload(budgetID: "printkit.stack-map-105", document: ReferenceDocument.stackMapName, pages: ReferenceDocument.stackMapPageCount,
             runDeltaLimit: 40_000_000, deltaLimit: 40_000_000),
    Workload(budgetID: "printkit.styled-cards", document: ReferenceDocument.styledCardsName, pages: ReferenceDocument.styledCardsPageCount,
             runDeltaLimit: 65_000_000, deltaLimit: 65_000_000),
]

private func runner() throws -> ProbeRunner {
    ProbeRunner(executable: try ProbeRunner.locate("printkit-probe", anchors: ProbeLocator.anchors(for: Anchor.self)))
}

/// `resource-budget.json` at the repository root: the declaration this test reads as data, and the one a checker reads.
private func declaredBudget(_ budgetID: String) throws -> BudgetInventory.Entry {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let inventory = try BudgetInventory.load(root.appendingPathComponent("resource-budget.json"))
    return try #require(inventory.budgets.first { $0.id == budgetID }, "resource-budget.json declares no budget \(budgetID)")
}

/// The renderer's budget: one 12 page export, measured in a fresh process by the meter (see `resource-budget.json`).
@Suite("Renderer probe: the declared budget in a fresh process", .serialized)
struct ProbeBudgetTests {
    @Test("the probe prints one meter line: named for the document, with a built mark, its pages and the time reference",
          arguments: workloads)
    func resultLineFormat(_ workload: Workload) throws {
        let document = workload.document
        let run = try runner().run(["--document", document])
        #expect(run.name == document)
        #expect(run.outcome == .ok)
        #expect(run.metric == (run.os == "linux" ? "VmHWM" : "ru_maxrss"))
        let delta = try run.delta()
        let runDelta = try #require(try run.runDelta(), "the probe must mark `built`: runDelta needs it")
        #expect(runDelta <= delta)
        #expect(run.extras["pages"] == String(workload.pages))
        #expect(try #require(run.extras["bytes"].flatMap { UInt64($0) }) > 10_000, "a 12 page PDF is not a few bytes")
        #expect(run.cpuNanoseconds > 0 && run.wallNanoseconds > 0)
        #expect(try #require(run.timeReference, "no usable reference in \(run.line)").nanoseconds > 0)
        #expect(try ResultLine.parse(run.line) == run)
    }

    @Test("the declaration carries the ceilings measured on 2026-12-16 and 2026-12-17, and times only relative to a reference",
          arguments: workloads)
    func declarationCarriesTheCeilings(_ workload: Workload) throws {
        let entry = try declaredBudget(workload.budgetID)
        #expect(entry.marks == ["built"])
        func limit(_ quantity: Quantity, _ configuration: BuildConfiguration) -> UInt64? {
            entry.ceilings.first { $0.quantity == quantity && $0.configuration == configuration }?.limit
        }
        #expect(limit(.runDelta, .release) == workload.runDeltaLimit)
        #expect(limit(.delta, .release) == workload.deltaLimit)
        #expect(limit(.delta, .debug) == workload.deltaLimit)
        #expect(entry.ceilings.contains { $0.quantity == .cpuTime && $0.ratio != nil && $0.configuration == .release })
        #expect(entry.ceilings.contains { $0.quantity == .cpuTime && $0.ratio != nil && $0.configuration == .debug })
    }

    @Test("the least of five fresh-process runs stays within every ceiling declared for the build configuration",
          arguments: workloads)
    func declaredBudgetEndToEnd(_ workload: Workload) throws {
        let document = workload.document
        let entry = try declaredBudget(workload.budgetID)
        let runs = try runner().runSet(["--document", document], runs: 5)
        let configuration = try #require(runs.first).configuration
        #expect(runs.allSatisfy { $0.timeReference != nil }, "every run must carry its own time reference")
        let verdict = entry.budget.evaluate(runs)
        print("PROBE \(configuration.rawValue) \(verdict)")
        #expect(verdict.passed, "\(verdict)")
        let declared = entry.ceilings.filter { $0.configuration == configuration }.count
        #expect(verdict.findings.count == declared, "every declared ceiling for \(configuration.rawValue) must be asserted, none skipped: \(verdict)")
        #expect(verdict.notMeasured.isEmpty, "\(verdict)")
    }

    @Test("the meter reads a known allocation in this probe, independent of the renderer")
    func selftestKnownAllocation() throws {
        try runner().verifyMeter(mebibytes: 64, tolerance: 0.05)
        try runner().verifyMeter(mebibytes: 16, tolerance: 0.1)
    }

    @Test("an unknown document or option is refused with exit status 2 and no measurement")
    func refusesUnknownArguments() throws {
        for arguments in [["--document", "no-such-document"], ["--bogus"], ["--document"]] {
            do {
                _ = try runner().run(arguments)
                Issue.record("arguments \(arguments) were accepted")
            } catch let error as ProbeError {
                guard case .exitedNonZero(let status, _) = error else {
                    Issue.record("arguments \(arguments): expected exitedNonZero, got \(error)")
                    continue
                }
                #expect(status == 2, "arguments \(arguments): status \(status)")
            }
        }
    }
}

#endif
