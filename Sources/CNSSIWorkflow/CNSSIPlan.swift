import Foundation
import CKData
import ComplianceKitCore

/// Every planned baseline for one request. Planning never changes the mSCP checkout.
public nonisolated struct CNSSIPlan: Sendable {
    public var repositoryURL: URL
    public var dataDirectory: URL
    public var mappingDigest: String
    public var curation: CNSSICuration
    public var baselines: [CNSSIBaselinePlan]
    /// Holds derived mapping CSVs; remove it with `discard()` once writing is finished.
    public var scratchDirectory: URL

    public var conflicts: [CNSSIBaselinePlan] { baselines.filter { !$0.conflicts.isEmpty } }

    public func requireCurated() throws {
        let groups = baselines.flatMap(\.conflicts)
        guard groups.isEmpty else {
            var unique: [[String]] = []
            for group in groups where !unique.contains(group) { unique.append(group) }
            throw CNSSIError.curationRequired(unique)
        }
    }

    /// Codes per rule across every planned baseline; rule files are shared by all platforms.
    public var codesByRule: [String: Set<CNSSICode>] {
        baselines.reduce(into: [:]) { result, plan in
            for (id, codes) in plan.codesByRule { result[id, default: []].formUnion(codes) }
        }
    }

    /// Uniform-level tags per rule across every planned baseline.
    public var tagsByRule: [String: Set<String>] {
        baselines.reduce(into: [:]) { result, plan in
            guard plan.profile.uniformLevel != nil else { return }
            for id in plan.generation.baseline.rules { result[id, default: []].insert(plan.profile.tag) }
        }
    }

    public func discard() {
        try? FileManager.default.removeItem(at: scratchDirectory)
    }
}

/// One target/profile baseline with CNSSI-specific findings.
public nonisolated struct CNSSIBaselinePlan: Sendable {
    public var target: RuleTarget
    public var profile: ImpactProfile
    public var generation: BaselineGenerationPlan
    /// Selected rule variants that configure one setting differently and need a curation decision.
    public var conflicts: [[String]]
    /// Curated organization-defined values for selected rules.
    public var organizationDefinedValues: [String: YAMLValue]

    public init(target: RuleTarget, profile: ImpactProfile, generation: BaselineGenerationPlan,
                conflicts: [[String]], organizationDefinedValues: [String: YAMLValue] = [:]) {
        self.target = target
        self.profile = profile
        self.generation = generation
        self.conflicts = conflicts
        self.organizationDefinedValues = organizationDefinedValues
    }

    public var baselineID: String { generation.baseline.id }

    /// The codes that select each rule, derived from the objective each matched control came from.
    public var codesByRule: [String: Set<CNSSICode>] {
        var result: [String: Set<CNSSICode>] = [:]
        for control in generation.coverage.controls {
            let codes = control.sources.compactMap(SecurityObjective.init(rawValue:)).map {
                CNSSICode(objective: $0, level: profile[$0])
            }
            for id in control.selectedRuleIDs { result[id, default: []].formUnion(codes) }
        }
        return result
    }

    /// Unmatched controls, classified so policy controls are not mistaken for missing rules.
    public var unmatchedControls: [String: ControlAssessment] {
        Dictionary(uniqueKeysWithValues: generation.coverage.unmatchedControls.map { ($0, ControlAssessment(control: $0)) })
    }
}

/// Why a mapped control has no rule.
public nonisolated enum ControlAssessment: String, Codable, Sendable, CaseIterable {
    /// `XX-1` policy and procedures controls, met by documentation rather than configuration.
    case policyAndProcedures = "policy-and-procedures"
    /// A technical control with no mSCP rule; assess separately or propose a rule.
    case noRule = "no-rule"

    public init(control: String) {
        let base = control.split(separator: "(").first.map(String.init) ?? control
        self = base.hasSuffix("-1") ? .policyAndProcedures : .noRule
    }
}
