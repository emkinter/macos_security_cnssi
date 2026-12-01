import Foundation
import ArgumentParser
import CNSSIWorkflow

struct HistoryCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "history",
        abstract: "List or compare written bundles from the local SwiftData generation history.",
        subcommands: [ListCommand.self, DiffCommand.self], defaultSubcommand: ListCommand.self)

    struct ListCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "list", abstract: "List generations, newest first.")

        @Option(name: .customLong("project"), help: "macos_security_cnssi checkout (default: current directory).")
        var project: String = "."

        @Option(name: .customLong("baseline"), help: "Only this baseline ID.")
        var baseline: String?

        func run() async throws {
            try await Self.perform(project: PlanningOptions.url(project), baseline: baseline)
        }

        @MainActor static func perform(project: URL, baseline: String?) throws {
            let entries = try CNSSIHistory(projectDirectory: project).entries(baselineID: baseline)
            guard !entries.isEmpty else { print("No generations recorded."); return }
            let formatter = ISO8601DateFormatter()
            for entry in entries {
                let id = String(entry.id.uuidString.prefix(8)).lowercased()
                let rules = entry.ruleCount.map { "\($0) rules" } ?? "unknown size"
                let detail = entry.summary == nil ? " (manifest only)" : ""
                print("\(id)  \(formatter.string(from: entry.createdAt))  \(entry.baselineID)  \(rules)\(detail)  \(entry.outputPath ?? "")")
            }
        }
    }

    struct DiffCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "diff",
            abstract: "Compare two generations, such as the same level on consecutive releases.")

        @Option(name: .customLong("project"), help: "macos_security_cnssi checkout (default: current directory).")
        var project: String = "."

        @Argument(help: "Older generation (ID prefix from `cnssi history list`).")
        var old: String

        @Argument(help: "Newer generation.")
        var new: String

        func run() async throws {
            try await Self.perform(project: PlanningOptions.url(project), old: old, new: new)
        }

        @MainActor static func perform(project: URL, old: String, new: String) throws {
            let history = try CNSSIHistory(projectDirectory: project)
            let before = try history.entry(matching: old), after = try history.entry(matching: new)
            guard let a = before.summary, let b = after.summary else {
                throw ValidationError("Both generations must have been written by `cnssi plan --write`; older entries hold only a manifest")
            }
            let diff = CNSSIGenerationDiff(from: a, to: b)
            print("\(a.baselineID) → \(b.baselineID)")
            guard !diff.isEmpty else { print("No differences."); return }
            func list(_ title: String, _ values: [String]) {
                guard !values.isEmpty else { return }
                print("\(title) (\(values.count)):")
                values.forEach { print("  \($0)") }
            }
            list("Added rules", diff.addedRules)
            list("Removed rules", diff.removedRules)
            list("Newly unmatched controls", diff.newlyUnmatchedControls)
            list("Newly matched controls", diff.newlyMatchedControls)
            list("Changed codes", diff.changedCodes.keys.sorted().map {
                "\($0): \(diff.changedCodes[$0]!.before.map(\.rawValue).joined(separator: ",")) → \(diff.changedCodes[$0]!.after.map(\.rawValue).joined(separator: ","))"
            })
            list("New exclusions", diff.addedExclusions)
            list("Dropped exclusions", diff.removedExclusions)
            if diff.mappingChanged { print("The CNSSI control table changed.") }
            if diff.curationChanged { print("The curation decisions changed.") }
        }
    }
}
