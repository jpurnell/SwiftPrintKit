import Foundation
import SwiftPrintKit
import SwiftPrintKitRenderer

/// The reference workload the probe measures: a stack-map-shaped report that comes to exactly twelve US Letter pages.
///
/// The shape is the one the dashboard prints: a summary, then layer tables of packages (name, layer, status as a word, version,
/// pass rate, notes), then a long gap list and its evidence paragraphs. It is deterministic: the same document every time.
public enum ReferenceDocument {
    /// The names the probe accepts for `--document`.
    public static let names = ["report-12-pages", "stack-map", "styled-cards"]

    /// The default document, the one the budget is calibrated on.
    public static let defaultName = "report-12-pages"

    /// The number of pages the reference document comes to on US Letter portrait. The probe refuses a build that does not.
    public static let pageCount = 12

    /// The number of pages the Stack Map document comes to on US Letter portrait.
    public static let stackMapPageCount = 17

    /// The pages `name` comes to on US Letter portrait, or `nil` for a name that is not in ``names``.
    public static func pageCount(named name: String) -> Int? {
        switch name {
        case defaultName: pageCount
        case stackMapName: stackMapPageCount
        case styledCardsName: styledCardsPageCount
        default: nil
        }
    }

    /// The name of the Stack Map shaped document: the dashboard export's real shape (105 packages in layer tables, 19 findings, 36
    /// gaps with prose of the real lengths), which is the workload the responsiveness work was measured on.
    public static let stackMapName = "stack-map"

    /// The document called `name`, or `nil` for a name that is not in ``names``.
    public static func document(named name: String) -> PrintDocument? {
        switch name {
        case defaultName: report()
        case stackMapName: stackMap()
        case styledCardsName: styledCards()
        default: nil
        }
    }

    /// The name of the styled document: the design-system look at the Stack Map's scale (a masthead, a grid of cards with chips, a table
    /// with chip and marker cells, and gap details held together), exported in the Swiss style.
    public static let styledCardsName = "styled-cards"

    /// The number of pages the styled document comes to on US Letter portrait in ``style(named:)``.
    public static let styledCardsPageCount = 17

    /// The style the document called `name` is exported in: the plain default for the older documents, the Swiss look (the label role,
    /// heavy rules, tones) for the styled one.
    public static func style(named name: String) -> PrintStyle {
        name == styledCardsName ? PrintStyle(metrics: PrintMetrics(), palette: .standard) : .standard
    }

    static func styledCards() -> PrintDocument {
        let tones: [(String, PrintTone)] = [("Open", .emphasis), ("Closed", .positive), ("In progress", .caution), ("Blocked", .negative), ("Planned", .neutral)]
        let cards = (0..<60).map { index -> PrintCard in
            let (word, tone) = tones[index % tones.count]
            return PrintCard(
                label: "#\(index + 1)", title: "Capability number \(index)",
                description: "Shared colour, type and spacing for every surface the portfolio prints on, described at some length.",
                chip: PrintChip(word, tone: tone), footer: "Builds on SwiftCLIKit and SwiftGUIKit")
        }
        let columns = [
            PrintColumn(title: "Package", priority: .required), PrintColumn(title: "Layer", priority: .normal),
            PrintColumn(title: "Status", priority: .required), PrintColumn(title: "Version", priority: ColumnPriority(40)),
            PrintColumn(title: "Notes", priority: .low),
        ]
        var table = PrintTable(
            id: "packages", columns: columns,
            rows: (0..<105).map { ["package-\($0)", "Layer \($0 % 7)", tones[$0 % 5].0, "1.\($0 % 9).0", "Checked against the corpus on every run."] })
        for row in 0..<105 { table.cellStyles[PrintCellAddress(row: row, column: 2)] = .chip(tones[row % 5].1, marker: .tone) }
        let details = (0..<36).map { index in
            PrintBlock.group(PrintGroup(id: "gap\(index)", blocks: [
                .heading(PrintHeading(id: "gap\(index).h", text: "#\(index + 1) Capability number \(index)", level: 3)),
                .paragraphs(PrintParagraphs(
                    id: "gap\(index).p", paragraphs: [String(repeating: "The capability is needed by several packages and described here at length. ", count: 6)],
                    keepWithNext: true)),
                .keyValues(PrintKeyValues(id: "gap\(index).kv", pairs: [
                    PrintKeyValue(key: "State", value: tones[index % 5].0, chipTone: tones[index % 5].1),
                    PrintKeyValue(key: "Builds on", value: "SwiftCLIKit, SwiftGUIKit")])),
            ]))
        }
        return PrintDocument(title: "Stack Map", subtitle: "Scanned today", sections: [
            PrintSection(id: "top", title: "", blocks: [.masthead(PrintMasthead(
                id: "masthead", title: "Stack Map", subtitle: "105 packages, 60 gaps",
                facts: [PrintMastheadFact(label: "Packages", value: "105"), PrintMastheadFact(label: "Gaps", value: "60")]))]),
            PrintSection(id: "gaps", title: "Gaps", blocks: [.cardGrid(PrintCardGrid(id: "cards", cards: cards))]),
            PrintSection(id: "packages", title: "Packages", blocks: [.table(table)]),
            PrintSection(id: "detail", title: "Gap detail", blocks: details),
        ])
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

    // MARK: Stack Map

    /// A deterministic stand-in for the dashboard's Stack Map export. The package counts per layer, the number of findings and gaps,
    /// and the lengths of the gap prose are those of the real map of 2026-12-17; the words are filler.
    static func stackMap() -> PrintDocument {
        func words(_ count: Int, seed: Int) -> String {
            let vocabulary = ["ledger", "closes", "quarter", "balance", "carried", "forward", "audit", "trail", "evidence", "kept",
                              "reader", "margin", "legible", "sentence", "boundary", "never", "lost", "repeated", "package", "gate"]
            var text = ""
            var index = UInt(seed)
            while text.count < count {
                text += (text.isEmpty ? "" : " ") + vocabulary[Int(index % UInt(vocabulary.count))]
                index = index &* 31 &+ 7
                if text.count % 97 < 6 { text += "." }
            }
            return String(text.prefix(count))
        }
        let layerSizes = [("Apps", 12), ("Services", 15), ("Tools", 28), ("Libraries", 24), ("Foundations", 18), ("Platforms", 8)]
        let layerColumns = [
            PrintColumn(title: "Package", priority: .required),
            PrintColumn(title: "Status", priority: .required),
            PrintColumn(title: "Version", priority: ColumnPriority(40)),
            PrintColumn(title: "Gate", priority: ColumnPriority(30)),
            PrintColumn(title: "Platforms", priority: .low),
        ]
        var sections: [PrintSection] = [
            PrintSection(id: "summary", title: "Summary", blocks: [
                .keyValues(PrintKeyValues(id: "summary.counts", pairs: (0..<7).map { PrintKeyValue(key: "Count \($0)", value: "\(100 + $0)") })),
                .heading(PrintHeading(id: "summary.status.heading", text: "Packages by status", level: 3)),
                .keyValues(PrintKeyValues(id: "summary.status", pairs: statuses.map { PrintKeyValue(key: $0, value: "21") })),
                .heading(PrintHeading(id: "summary.platforms.heading", text: "Packages by platform", level: 3)),
                .keyValues(PrintKeyValues(id: "summary.platforms", pairs: ["macOS", "iOS", "visionOS", "Linux", "Android"].map { PrintKeyValue(key: $0, value: "40") })),
            ]),
            PrintSection(id: "attention", title: "Needs attention", blocks: [
                .paragraphs(PrintParagraphs(id: "attention.counts", paragraphs: ["19 to act on, 0 for information"])),
                .table(PrintTable(
                    id: "attention.unplaced",
                    columns: [PrintColumn(title: "Package", priority: .required), PrintColumn(title: "Severity", priority: .normal),
                              PrintColumn(title: "Reason", priority: .required)],
                    rows: (0..<19).map { ["Package\($0)", "Warning", words(60 + $0 * 3, seed: $0)] })),
            ]),
        ]
        var number = 0
        for (name, count) in layerSizes {
            let rows = (0..<count).map { index -> [String] in
                number += 1
                return ["Package\(number)", statuses[number % statuses.count], "1.\(number % 9).\(number % 4)",
                        "\(number % 12) of 12 checks, \(number % 3) warnings", "macOS, iOS, visionOS, Linux, Android"]
            }
            sections.append(PrintSection(id: "layer.\(name)", title: name, blocks: [
                .paragraphs(PrintParagraphs(id: "layer.\(name).summary", paragraphs: [words(90, seed: count)])),
                .table(PrintTable(id: "layer.\(name)", columns: layerColumns, rows: rows)),
            ]))
        }
        let reasoningLengths = [21, 26, 63, 80, 117, 141, 165, 183, 307, 385, 449, 562, 661, 678, 721, 744, 1038, 1625, 3928,
                                21, 51, 73, 107, 133, 152, 176, 217, 379, 408, 458, 657, 666, 697, 724, 838, 1186]
        var details: [PrintBlock] = []
        for (index, length) in reasoningLengths.enumerated() {
            details.append(.heading(PrintHeading(id: "gap.\(index).heading", text: "#\(index + 1) Capability gap \(index + 1)", level: 3)))
            details.append(.paragraphs(PrintParagraphs(
                id: "gap.\(index).text", paragraphs: [words(50 + index * 3, seed: index), words(length, seed: index + 50)])))
            details.append(.keyValues(PrintKeyValues(id: "gap.\(index).facts", pairs: [
                PrintKeyValue(key: "State", value: "Open"), PrintKeyValue(key: "Builds on", value: "PackageA, PackageB, PackageC"),
            ])))
        }
        sections.append(PrintSection(id: "gaps.open", title: "Open gaps", blocks: details))
        return PrintDocument(title: "Stack Map", subtitle: "105 packages · 36 gaps", sections: sections)
    }
}
