import Foundation
import ArgumentParser
import CNSSIWorkflow

struct PlanCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "plan",
        abstract: "Plan CNSSI-1253 baselines and, with --write, save validated bundles under builds/.",
        discussion: "Bundles are never overwritten. Each written bundle is recorded in the local generation history.")

    @OptionGroup var planning: PlanningOptions

    @Option(name: .customLong("output"), help: "Parent folder for bundles (default: builds/<platform>_<version>_cnssi-1253).")
    var output: String?

    @Flag(name: .customLong("write"), help: "Write the bundles. Without it, only a preview is shown.")
    var write = false

    func run() async throws {
        try await Self.perform(planning.resolve(), output: output.map(PlanningOptions.url), write: write)
    }

    @MainActor static func perform(_ input: PlanningInput, output: URL?, write: Bool) async throws {
        let plan = try await CNSSIActions.makePlan(input)
        defer { plan.discard() }
        let writer = CNSSIBundleWriter(projectDirectory: input.project)
        CNSSIActions.report(plan, writer: writer, parent: output)
        guard write else {
            print("\nPreview complete. Add --write to save bundles. The mSCP checkout is unchanged.")
            return
        }
        let summaries = try writer.write(plan, parent: output)
        let history = try CNSSIHistory(projectDirectory: input.project)
        for summary in summaries {
            try history.record(summary)
            print("Wrote \(summary.outputPath ?? summary.baselineID)")
        }
    }
}
