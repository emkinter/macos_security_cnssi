import Foundation
import ComplianceKitCore
import CNSSIWorkflow

/// Main-actor implementations behind the commands; the commands only parse arguments.
@MainActor enum CNSSIActions {
    static func makePlan(_ input: PlanningInput) async throws -> CNSSIPlan {
        await CKLogger.shared.setDestinations([])
        let curation = try input.curation.map(CNSSICuration.load) ?? .empty
        if let url = input.curation { print("Curation: \(CNSSIBundleWriter.relativePath(from: input.project, to: url))") }
        return try await CNSSIWorkflow().plan(CNSSIPlanRequest(repositoryURL: input.repository, dataDirectory: input.data,
            targets: input.targets, profiles: input.profiles, curation: curation))
    }

    static func report(_ plan: CNSSIPlan, writer: CNSSIBundleWriter? = nil, parent: URL? = nil) {
        for baseline in plan.baselines {
            let generation = baseline.generation
            let unmatched = baseline.unmatchedControls
            let policy = unmatched.filter { $0.value == .policyAndProcedures }.keys.sorted(by: CNSSIMappingTable.controlOrder)
            let gaps = unmatched.filter { $0.value == .noRule }.keys.sorted(by: CNSSIMappingTable.controlOrder)
            print("\n\(baseline.baselineID): \(generation.baseline.rules.count) rules in \(generation.baseline.sections.count) sections")
            print("  Mapped controls: \(generation.coverage.controls.count); unmatched: \(unmatched.count) (\(policy.count) policy and procedures, \(gaps.count) without a rule)")
            if !gaps.isEmpty { print("  Without a rule: \(gaps.joined(separator: ", "))") }
            if !generation.manifest.exclusions.isEmpty {
                print("  Curated out: \(generation.manifest.exclusions.keys.sorted().joined(separator: ", "))")
            }
            if !baseline.organizationDefinedValues.isEmpty {
                print("  Organization-defined values: \(baseline.organizationDefinedValues.keys.sorted().joined(separator: ", "))")
            }
            for group in baseline.conflicts { print("  Curation required: \(group.joined(separator: ", "))") }
            if let writer {
                print("  Output: \(CNSSIBundleWriter.relativePath(from: writer.projectDirectory, to: writer.destination(for: baseline, parent: parent)))")
            }
        }
        if !plan.conflicts.isEmpty {
            print("\nAdd decisions for the conflicting variants to the curation file before writing.")
        }
    }

    static func report(_ edits: SourceEditPlan, relativeTo base: URL) {
        for change in edits.changes {
            let verb = change.original == nil ? "create" : "update"
            print("  \(verb) \(CNSSIBundleWriter.relativePath(from: base, to: change.url)) [\(change.fields.joined(separator: ", "))]")
        }
    }
}
