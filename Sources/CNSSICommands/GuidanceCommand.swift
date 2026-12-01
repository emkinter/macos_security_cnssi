import Foundation
import ArgumentParser
import ComplianceKitCore
import CNSSIWorkflow

struct GuidanceCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "guidance",
        abstract: "Render guidance, profiles or scripts for one planned baseline, without merging anything into mSCP.")

    @OptionGroup var planning: PlanningOptions

    @Option(name: .customLong("artifacts"), help: "Comma-separated: \(GuidanceArtifact.allCases.map(\.rawValue).joined(separator: ", ")).")
    var artifacts: String = "html,pdf"

    @Option(name: .customLong("organization"), help: "Organization shown in the guidance.")
    var organization: String = "macOS Security Compliance Project"

    @Option(name: .customLong("output"), help: "New folder for the artifacts. Without it, only a preview is shown.")
    var output: String?

    func run() async throws {
        let input = try planning.resolve()
        guard input.targets.count == 1, input.profiles.count == 1 else {
            throw ValidationError("Choose exactly one --platform and one --level or --profile")
        }
        let kinds = try artifacts.split(separator: ",").map { name -> GuidanceArtifact in
            guard let kind = GuidanceArtifact(rawValue: name.trimmingCharacters(in: .whitespaces)) else {
                throw ValidationError("Unknown artifact \(name)")
            }
            return kind
        }
        try await Self.perform(input, artifacts: Set(kinds), organization: organization, output: output.map(PlanningOptions.url))
    }

    @MainActor static func perform(_ input: PlanningInput, artifacts: Set<GuidanceArtifact>, organization: String, output: URL?) async throws {
        let plan = try await CNSSIActions.makePlan(input)
        defer { plan.discard() }
        try plan.requireCurated()
        guard let baseline = plan.baselines.first else { return }
        let files = try await CNSSIGuidance().plan(baseline, repositoryURL: input.repository, artifacts: artifacts, organization: organization)
        for diagnostic in files.diagnostics { print("\(diagnostic.path): \(diagnostic.message)") }
        print("\(baseline.baselineID): \(files.files.count) files")
        for file in files.files { print("  \(file.path)") }
        guard let output else {
            print("Preview only. Add --output <new folder> to write them.")
            return
        }
        try files.write(to: output)
        print("Wrote \(output.path)")
    }
}
