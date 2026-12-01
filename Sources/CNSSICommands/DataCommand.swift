import Foundation
import ArgumentParser
import CNSSIWorkflow

struct DataCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "data",
        abstract: "Keep the canonical CNSSI-1253 control table and the nine per-objective CSVs in step.",
        subcommands: [ConsolidateCommand.self, SplitCommand.self])

    struct ConsolidateCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "consolidate",
            abstract: "Create \(CNSSIMappingTable.canonicalFilename) from the nine per-objective CSVs.")

        @Option(name: .customLong("data"), help: "Mapping directory.")
        var data: String = "data/cnssi-1253_2022.12.22_csv"

        @Flag(name: .customLong("write"), help: "Write the file. Without it, only a preview is shown.")
        var write = false

        func run() async throws { try await Self.perform(directory: PlanningOptions.url(data), write: write) }

        @MainActor static func perform(directory: URL, write: Bool) throws {
            let table = try CNSSIMappingTable.loadObjectiveFiles(in: directory)
            let url = directory.appendingPathComponent(CNSSIMappingTable.canonicalFilename)
            DataCommand.summarize(table)
            guard write else { print("Preview only. Add --write to create \(url.lastPathComponent)."); return }
            guard !FileManager.default.fileExists(atPath: url.path) else { throw ValidationError("\(url.path) already exists") }
            try Data(table.canonicalCSV.utf8).write(to: url, options: .atomic)
            print("Wrote \(url.path)")
        }
    }

    struct SplitCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "split",
            abstract: "Regenerate the nine per-objective CSVs (for mSCP's generate_mapping.py) from \(CNSSIMappingTable.canonicalFilename).")

        @Option(name: .customLong("data"), help: "Mapping directory.")
        var data: String = "data/cnssi-1253_2022.12.22_csv"

        @Flag(name: .customLong("write"), help: "Write the files. Without it, only a preview is shown.")
        var write = false

        func run() async throws { try await Self.perform(directory: PlanningOptions.url(data), write: write) }

        @MainActor static func perform(directory: URL, write: Bool) throws {
            let url = directory.appendingPathComponent(CNSSIMappingTable.canonicalFilename)
            let table = try CNSSIMappingTable(canonicalCSV: String(contentsOf: url, encoding: .utf8))
            DataCommand.summarize(table)
            // Compare content, not bytes: row order and line endings in hand-made CSVs are irrelevant.
            let existing = try? CNSSIMappingTable.loadObjectiveFiles(in: directory)
            var changed: [(URL, String)] = []
            for code in CNSSICode.allCases {
                let file = directory.appendingPathComponent(CNSSIMappingTable.objectiveFilename(for: code))
                if existing.map({ Set($0.controls(for: code)) }) != Set(table.controls(for: code)) {
                    changed.append((file, table.objectiveCSV(for: code)))
                }
            }
            changed.forEach { print("  update \($0.0.lastPathComponent)") }
            guard !changed.isEmpty else { print("The per-objective CSVs already match."); return }
            guard write else { print("Preview only. Add --write to update them."); return }
            for (file, text) in changed { try Data(text.utf8).write(to: file, options: .atomic) }
            print("Updated \(changed.count) files")
        }
    }

    @MainActor static func summarize(_ table: CNSSIMappingTable) {
        print("\(table.controls.count) controls")
        for code in CNSSICode.allCases { print("  \(code.rawValue): \(table.controls(for: code).count)") }
    }
}
