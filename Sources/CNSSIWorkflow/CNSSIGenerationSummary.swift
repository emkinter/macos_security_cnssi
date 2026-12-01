import Foundation
import ComplianceKitCore

/// What one written bundle contains. Stored as `cnssi.json` in the bundle and in the generation history.
public nonisolated struct CNSSIGenerationSummary: Codable, Sendable {
    public static let filename = "cnssi.json"
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var baselineID: String
    public var target: RuleTarget
    public var profile: ImpactProfile
    public var ruleIDs: [String]
    public var codesByRule: [String: [CNSSICode]]
    public var unmatchedControls: [String: ControlAssessment]
    public var excludedRules: [String: String]
    public var organizationDefinedValueRules: [String]
    /// SHA-256 of the canonical control table, independent of how it was stored on disk.
    public var mappingDigest: String
    public var curationDigest: String
    /// Relative to the CNSSI project when inside it.
    public var outputPath: String?
    public var manifest: GenerationManifest

    public init(plan: CNSSIBaselinePlan, mappingDigest: String, curation: CNSSICuration, outputPath: String?, manifest: GenerationManifest) throws {
        schemaVersion = Self.currentSchemaVersion
        baselineID = plan.baselineID
        target = plan.target
        profile = plan.profile
        ruleIDs = plan.generation.baseline.rules.sorted()
        codesByRule = plan.codesByRule.mapValues { $0.sorted() }
        unmatchedControls = plan.unmatchedControls
        excludedRules = plan.generation.manifest.exclusions
        organizationDefinedValueRules = plan.organizationDefinedValues.keys.sorted()
        self.mappingDigest = mappingDigest
        curationDigest = BaselineWorkflow.digest(try curation.data())
        self.outputPath = outputPath
        self.manifest = manifest
    }

    public func data() throws -> Data { try BaselineWorkflow.json(self) }
}

/// Differences between two generations, typically the same profile on consecutive releases.
public nonisolated struct CNSSIGenerationDiff: Equatable, Sendable {
    public var addedRules: [String]
    public var removedRules: [String]
    public var newlyUnmatchedControls: [String]
    public var newlyMatchedControls: [String]
    public var changedCodes: [String: (before: [CNSSICode], after: [CNSSICode])]
    public var addedExclusions: [String]
    public var removedExclusions: [String]
    public var mappingChanged: Bool
    public var curationChanged: Bool

    public init(from old: CNSSIGenerationSummary, to new: CNSSIGenerationSummary) {
        let before = Set(old.ruleIDs), after = Set(new.ruleIDs)
        addedRules = after.subtracting(before).sorted()
        removedRules = before.subtracting(after).sorted()
        let oldUnmatched = Set(old.unmatchedControls.keys), newUnmatched = Set(new.unmatchedControls.keys)
        newlyUnmatchedControls = newUnmatched.subtracting(oldUnmatched).sorted(by: CNSSIMappingTable.controlOrder)
        newlyMatchedControls = oldUnmatched.subtracting(newUnmatched).sorted(by: CNSSIMappingTable.controlOrder)
        changedCodes = [:]
        for id in before.intersection(after) where old.codesByRule[id] != new.codesByRule[id] {
            changedCodes[id] = (old.codesByRule[id] ?? [], new.codesByRule[id] ?? [])
        }
        addedExclusions = Set(new.excludedRules.keys).subtracting(old.excludedRules.keys).sorted()
        removedExclusions = Set(old.excludedRules.keys).subtracting(new.excludedRules.keys).sorted()
        mappingChanged = old.mappingDigest != new.mappingDigest
        curationChanged = old.curationDigest != new.curationDigest
    }

    public var isEmpty: Bool {
        addedRules.isEmpty && removedRules.isEmpty && newlyUnmatchedControls.isEmpty && newlyMatchedControls.isEmpty
            && changedCodes.isEmpty && addedExclusions.isEmpty && removedExclusions.isEmpty && !mappingChanged && !curationChanged
    }

    public static func == (lhs: CNSSIGenerationDiff, rhs: CNSSIGenerationDiff) -> Bool {
        lhs.addedRules == rhs.addedRules && lhs.removedRules == rhs.removedRules
            && lhs.newlyUnmatchedControls == rhs.newlyUnmatchedControls && lhs.newlyMatchedControls == rhs.newlyMatchedControls
            && lhs.changedCodes.mapValues { [$0.before, $0.after] } == rhs.changedCodes.mapValues { [$0.before, $0.after] }
            && lhs.addedExclusions == rhs.addedExclusions && lhs.removedExclusions == rhs.removedExclusions
            && lhs.mappingChanged == rhs.mappingChanged && lhs.curationChanged == rhs.curationChanged
    }
}
