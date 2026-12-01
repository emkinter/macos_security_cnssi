import Foundation
import CKData
import ComplianceKitCore

/// Installs planned baselines into an mSCP `custom/` directory instead of editing upstream rules.
///
/// All planned levels are combined into one reviewable change set, so a rule selected by
/// several levels receives every tag and code in a single file. Unrelated custom content is kept.
public struct CNSSIInstallation {
    public init() {}

    public static func defaultCustomDirectory(repositoryURL: URL) -> URL {
        repositoryURL.appendingPathComponent("custom")
    }

    public func plan(_ plan: CNSSIPlan, customDirectory: URL) async throws -> SourceEditPlan {
        try plan.requireCurated()
        var edits = try await MappingWorkflow().customizations(plan.baselines.map(\.generation), to: customDirectory)

        var values: [String: YAMLValue] = [:]
        for baseline in plan.baselines {
            for (id, value) in baseline.organizationDefinedValues {
                if let existing = values[id], existing != value {
                    throw CNSSIError.invalidRequest("\(id) has different organization-defined values per level; one custom rule file can hold only one")
                }
                values[id] = value
            }
        }
        guard !values.isEmpty else { return edits }
        for index in edits.changes.indices {
            let id = edits.changes[index].url.deletingPathExtension().lastPathComponent
            guard edits.changes[index].url.path.contains("/rules/"), let value = values[id] else { continue }
            let document = try YAMLValue.parse(String(decoding: edits.changes[index].replacement, as: UTF8.self))
                .merging(.mapping(["odv": .mapping(["custom": value])]))
            edits.changes[index].replacement = Data(try document.yaml().utf8)
            edits.changes[index].fields.append("odv.custom")
        }
        return edits
    }
}

/// Renders guidance, profiles and scripts straight from an in-memory plan; nothing is merged first.
public struct CNSSIGuidance {
    public init() {}

    public func plan(_ baseline: CNSSIBaselinePlan, repositoryURL: URL, artifacts: Set<GuidanceArtifact>,
                     organization: String) async throws -> ArtifactPlan {
        let request = GuidanceGenerationRequest(repositoryURL: repositoryURL, artifacts: artifacts, organization: organization,
                                                includeTags: true)
        return try await GuidanceWorkflow().plan(request, tailoredPlan: baseline.generation)
    }
}
