import Foundation
import ArgumentParser
import ComplianceKitCore

struct MigrateCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "migrate",
        abstract: "Convert a legacy baseline (such as builds/sonoma_cnssi-1253/cnssi-1253_high/baseline/cnssi-1253_high.yaml) to the current format.",
        discussion: "Rules are reassigned to the current mSCP sections. Rules the checkout no longer has are reported, not dropped silently.")

    @Argument(help: "Legacy baseline YAML file.")
    var source: String

    @Option(name: .customLong("macos-security"), help: "mSCP checkout (default: ../macos_security).")
    var repository: String = "../macos_security"

    @Option(name: .customLong("platform"), help: "macOS, iOS or visionOS.")
    var platform: String = "macOS"

    @Option(name: .customLong("version"), help: "Target release, such as 27.0.")
    var version: String

    @Option(name: .customLong("id"), help: "New baseline ID.")
    var id: String?

    @Option(name: .customLong("output"), help: "New folder for the migrated baseline. Without it, only a preview is shown.")
    var output: String?

    func run() async throws {
        guard let platform = ContentPlatform(name: platform) else { throw ValidationError("Unknown --platform \(platform)") }
        try await Self.perform(source: PlanningOptions.url(source), repository: PlanningOptions.url(repository),
            target: RuleTarget(platform: platform, version: version), id: id, output: output.map(PlanningOptions.url))
    }

    @MainActor static func perform(source: URL, repository: URL, target: RuleTarget, id: String?, output: URL?) async throws {
        await CKLogger.shared.setDestinations([])
        let plan = try await LegacyBaselineMigration().plan(source: source, repositoryURL: repository, target: target, id: id)
        for diagnostic in plan.diagnostics { print("\(diagnostic.path): \(diagnostic.message)") }
        print("\(plan.baselineID): \(plan.files.count) files")
        for file in plan.files { print("  \(file.path)") }
        guard let output else {
            print("Preview only. Add --output <new folder> to write it.")
            return
        }
        try plan.write(to: output)
        print("Wrote \(output.path)")
    }
}
