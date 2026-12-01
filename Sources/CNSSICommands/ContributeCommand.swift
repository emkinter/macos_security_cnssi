import Foundation
import ArgumentParser
import ComplianceKitCore
import CNSSIWorkflow

struct ContributeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "contribute",
        abstract: "Prepare upstream usnistgov/macos_security changes in your mSCP checkout.",
        discussion: """
        Plans cover macOS, iOS and visionOS and all three levels unless you narrow them, because rule
        files are shared by every platform. Only CNSSI fields change and mSCP formatting is kept.
        Nothing is committed, pushed or opened as a pull request.
        """,
        subcommands: [ReferencesCommand.self, BaselineCommand.self])

    struct ReferencesCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "references",
            abstract: "Set references.cnss.cnssi-1253 on every rule a CNSSI-1253 mapping selects.",
            discussion: "Use --code to update one code at a time, for example to make one commit per code.")

        @OptionGroup var planning: PlanningOptions

        @Option(name: .customLong("code"), help: "Only update these codes (CH, CM, CL, IH, IM, IL, AH, AM, AL). Repeatable.")
        var codes: [String] = []

        @Option(name: .customLong("report"), help: "Also write a Markdown summary, for example for a pull request description.")
        var report: String?

        @Flag(name: .customLong("apply"), help: "Edit the rule files. Without it, only a preview is shown.")
        var apply = false

        func run() async throws {
            let only = try codes.isEmpty ? nil : Set(codes.map { text -> CNSSICode in
                guard let code = CNSSICode(rawValue: text) else { throw ValidationError("Unknown code \(text)") }
                return code
            })
            try await ContributeCommand.perform(planning.resolve(defaultPlatforms: [.macOS, .iOS, .visionOS]),
                kind: .references(only), report: report.map(PlanningOptions.url), apply: apply)
        }
    }

    struct BaselineCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "baseline",
            abstract: "Fix cnssi-1253_<level> rule tags and regenerate the upstream cnssi-1253 baseline files.")

        @OptionGroup var planning: PlanningOptions

        @Option(name: .customLong("report"), help: "Also write a Markdown summary, for example for a pull request description.")
        var report: String?

        @Flag(name: .customLong("apply"), help: "Edit the rule and baseline files. Without it, only a preview is shown.")
        var apply = false

        func run() async throws {
            try await ContributeCommand.perform(planning.resolve(defaultPlatforms: [.macOS, .iOS, .visionOS]),
                kind: .baseline, report: report.map(PlanningOptions.url), apply: apply)
        }
    }

    enum Kind: Sendable { case references(Set<CNSSICode>?), baseline }

    @MainActor static func perform(_ input: PlanningInput, kind: Kind, report: URL?, apply: Bool) async throws {
        let plan = try await CNSSIActions.makePlan(input)
        defer { plan.discard() }
        CNSSIActions.report(plan)
        let contribution: CNSSIContributionPlan
        let title: String
        switch kind {
        case .references(let only):
            contribution = try await CNSSIContribution().referencesPlan(plan, only: only)
            title = "CNSSI-1253 references" + (only.map { " (" + $0.sorted().map(\.rawValue).joined(separator: ", ") + ")" } ?? "")
        case .baseline:
            contribution = try await CNSSIContribution().baselinePlan(plan)
            title = "CNSSI-1253 baselines"
        }
        let markdown = CNSSIContributionReport(title: title, plan: plan, contribution: contribution).markdown
        print("\n" + markdown)
        if let report {
            try Data(markdown.utf8).write(to: report, options: .atomic)
            print("Wrote \(report.path)")
        }
        guard !contribution.isEmpty else { return }
        guard apply else {
            print("Preview only. Add --apply to edit \(contribution.entries.count) files in \(input.repository.path).")
            return
        }
        try contribution.apply()
        print("Edited \(contribution.entries.count) files. Review them with `git diff` in \(input.repository.path).")
    }
}
