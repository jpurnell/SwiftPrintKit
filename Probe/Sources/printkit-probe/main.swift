import Foundation
import PrintProbeSupport
import SwiftPrintKit
import SwiftPrintKitRenderer
import SwiftResourceMeter

// printkit-probe: the fresh-process probe for SwiftPrintKit's renderer, on SwiftResourceMeter.
//
// One run measures one export in a process that does nothing else, and prints exactly ONE result line (`meter=1 ...`) on standard
// output: the peak resident size before the document is built (`baseline`), after it is built and before the export runs
// (`built`), and after the export (`peak`); the process's CPU and wall time; and, as the adopter's own counters, `x_pages` and
// `x_bytes`, and the time reference measured immediately before and after the run. `delta` is the whole job, document included;
// `runDelta` is the export's own growth with the document already held by the caller. The first export in a process also pays
// for loading SwiftUI, which is part of what a user's first export costs, and is in the number.
//
// Options (exactly one mode):
//   --document <name>          a named reference document (default: the one the budget is calibrated on)
//   --selftest-allocate <MiB>  validate the meter: allocate and touch a known number of MiB, report the same line shape
//
// Exit status: 0 with the line on success; 2 for a usage error; 1 if the reference document does not export to its pinned page
// count or the meter fails (a measurement of a broken run is never printed as a result).

enum Mode {
    case document(String)
    case selftest(Int)
}

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("printkit-probe: \(message)\n".utf8))
    exit(status)
}

func parse(_ arguments: [String]) -> Mode {
    var rest = arguments[...]
    var mode: Mode?
    while let option = rest.popFirst() {
        guard mode == nil else { fail("only one of --document and --selftest-allocate may be given", status: 2) }
        guard let value = rest.popFirst() else { fail("\(option) needs a value", status: 2) }
        switch option {
        case "--document":
            guard ReferenceDocument.names.contains(value) else {
                fail("unknown document; known: \(ReferenceDocument.names.joined(separator: ", "))", status: 2)
            }
            mode = .document(value)
        case "--selftest-allocate":
            guard let mebibytes = Int(value), MeterSelfTest.mebibyteRange.contains(mebibytes) else {
                fail("--selftest-allocate needs a whole number of MiB from 1 to 4096", status: 2)
            }
            mode = .selftest(mebibytes)
        default: fail("unknown option \(option)", status: 2)
        }
    }
    return mode ?? .document(ReferenceDocument.defaultName)
}

/// Builds the document (so its bytes are in `delta`), marks it built, exports once and finishes the run.
@MainActor
func measureExport(name: String) throws(MeterError) -> ResourceMeasurement {
    var run = try Run.begin()
    guard let document = ReferenceDocument.document(named: name) else { fail("unknown document", status: 2) }
    try run.markBuilt()
    let printed: PrintedDocument
    do {
        printed = try PDFExporter(style: ReferenceDocument.style(named: name)).export(document, paper: .usLetter)
    } catch {
        fail("the reference document did not export (\(error))", status: 1)
    }
    let expected = ReferenceDocument.pageCount(named: name) ?? ReferenceDocument.pageCount
    guard printed.pageCount == expected else {
        fail("the reference document came to \(printed.pageCount) pages, not \(expected)", status: 1)
    }
    return try run.finish(
        name: name, outcome: .ok, extras: ["pages": String(printed.pageCount), "bytes": String(printed.data.count)])
}

do {
    switch parse(Array(CommandLine.arguments.dropFirst())) {
    case .selftest(let mebibytes):
        print(try MeterSelfTest.allocate(mebibytes: mebibytes).line)
    case .document(let name):
        let bracketed = try TimeReference.bracket { () throws(MeterError) -> ResourceMeasurement in
            try MainActor.assumeIsolated { Result { () throws(MeterError) -> ResourceMeasurement in try measureExport(name: name) } }.get()
        }
        print(try bracketed.value.adding(extras: bracketed.reference.extras).line)
    }
} catch {
    fail("the meter failed: \(error)", status: 1)
}
