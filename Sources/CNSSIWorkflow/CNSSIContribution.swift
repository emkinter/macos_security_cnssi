import Foundation
import CKData
import ComplianceKitCore

/// Prepares the two upstream pull requests for usnistgov/macos_security as reviewable source edits:
///
/// - **References**: `references.cnss.cnssi-1253: [CH, IH, …]` on every rule a CNSSI mapping selects.
/// - **Baselines**: `cnssi-1253_<level>` rule tags and the regenerated `cnssi-1253_<level>_<platform>_<version>` files.
///
/// Edits keep mSCP formatting and touch only the CNSSI fields. Nothing is committed or pushed;
/// `SourceEditPlan.apply()` rejects files that changed after planning.
public struct CNSSIContribution {
    public static let referencePath = ["references", "cnss", "cnssi-1253"]
    /// Rules whose classification places them in mSCP's fixed sections; their CNSSI tags are left as they are.
    static let unmanagedClassifications: Set<RuleClassification> = [.inherent, .permanent, .notApplicable, .supplemental]

    /// Top-level keys that follow `tags` in upstream rule files.
    static let keysAfterTags = ["mobileconfig", "mobileconfig_info", "ddm_info", "customized", "odv", "severity"]

    public init() {}

    // MARK: References

    /// - Parameter only: Codes to update; other codes already in a rule are kept. Nil updates all nine.
    public func referencesPlan(_ plan: CNSSIPlan, only: Set<CNSSICode>? = nil) async throws -> CNSSIContributionPlan {
        try plan.requireCurated()
        let (rules, unmappable) = try await Self.managedRules(plan)
        let computed = plan.codesByRule
        let editor = MSCPSourceEditor()
        var result = CNSSIContributionPlan()
        result.unmappableRules = unmappable
        for (id, url) in rules {
            let original = try Data(contentsOf: url)
            let text = String(decoding: original, as: UTF8.self)
            let existingText = try editor.list(at: Self.referencePath, in: text) ?? []
            let existing = try existingText.map { value -> CNSSICode in
                guard let code = CNSSICode(rawValue: value) else {
                    throw CNSSIError.invalidData("\(id) has an unknown CNSSI-1253 reference: \(value)")
                }
                return code
            }
            var desired = computed[id] ?? []
            if let only {
                desired = Set(existing.filter { !only.contains($0) }).union(desired.intersection(only))
            }
            let codes = desired.sorted()
            guard codes != existing else { continue }
            let replacement = try editor.settingList(codes.map(\.rawValue), at: Self.referencePath, in: text)
            result.append(url: url, ruleID: id, original: original, replacement: replacement,
                          field: Self.referencePath.joined(separator: "."),
                          change: .init(before: existing.map(\.rawValue), after: codes.map(\.rawValue)))
        }
        try Self.validate(result, repositoryURL: plan.repositoryURL)
        return result
    }

    // MARK: Baselines

    public func baselinePlan(_ plan: CNSSIPlan) async throws -> CNSSIContributionPlan {
        try plan.requireCurated()
        let levels = Set(plan.baselines.compactMap(\.profile.uniformLevel))
        guard !levels.isEmpty, plan.baselines.allSatisfy({ $0.profile.uniformLevel != nil }) else {
            throw CNSSIError.invalidRequest("Upstream baselines exist only for uniform levels (low, moderate, high)")
        }
        let managedTags = Set(levels.map(\.tag))
        let (rules, unmappable) = try await Self.managedRules(plan)
        let wanted = plan.tagsByRule
        let editor = MSCPSourceEditor()
        var result = CNSSIContributionPlan()
        result.unmappableRules = unmappable

        // 1. Rule tags.
        var retagged: [URL: String] = [:]
        for (id, url) in rules {
            let original = try Data(contentsOf: url)
            let text = String(decoding: original, as: UTF8.self)
            let tags = try editor.list(at: ["tags"], in: text) ?? []
            let keep = wanted[id] ?? []
            var desired = tags.filter { !managedTags.contains($0) || keep.contains($0) }
            desired += keep.sorted().filter { !desired.contains($0) }
            guard desired != tags else { continue }
            let replacement = try editor.settingList(desired, at: ["tags"], in: text, preservingOrder: true,
                                                     insertingBefore: Self.keysAfterTags)
            retagged[url] = replacement
            result.append(url: url, ruleID: id, original: original, replacement: replacement, field: "tags",
                          change: .init(before: tags.filter(managedTags.contains), after: desired.filter(managedTags.contains)))
        }

        // 2. Baseline files, regenerated from the edited tags with ComplianceKit's tag-based selection.
        let repository = CKRepository(rootPath: plan.repositoryURL)
        let scratch = plan.scratchDirectory.appendingPathComponent("rules")
        try? FileManager.default.removeItem(at: scratch)
        try FileManager.default.createDirectory(at: plan.scratchDirectory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: repository.rulesDirectory, to: scratch)
        let rulesRoot = repository.rulesDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        for (url, text) in retagged {
            let relative = String(url.resolvingSymlinksInPath().standardizedFileURL.path.dropFirst(rulesRoot.count))
            try Data(text.utf8).write(to: scratch.appendingPathComponent(relative), options: .atomic)
        }
        for baseline in plan.baselines {
            let target = baseline.target
            let generated = try await BaselineSelectionWorkflow().plan(BaselineSelectionRequest(
                repositoryURL: plan.repositoryURL, target: target, keyword: baseline.profile.tag,
                id: CNSSIWorkflow.baselineID(profile: baseline.profile, target: target),
                title: CNSSIWorkflow.title(profile: baseline.profile, target: target),
                description: CNSSIWorkflow.description(profile: baseline.profile, target: target),
                rulesDirectory: scratch)).baseline
            let url = repository.baselinesDirectory.appendingPathComponent(target.platform.metadataKey)
                .appendingPathComponent(generated.id + ".yaml")
            let original = FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
            let renderer = MSCPBaselineRenderer()
            let replacement = try original.map { try renderer.replacingProfile(of: String(decoding: $0, as: UTF8.self), with: generated) }
                ?? renderer.document(for: generated)
            let previous = try original.map { try YAMLValue.parse(String(decoding: $0, as: UTF8.self)) }
            let before = previous?["profile"]?.array?.flatMap { $0["rules"]?.strings ?? [] } ?? []
            guard original.map({ String(decoding: $0, as: UTF8.self) }) != replacement else { continue }
            result.append(url: url, ruleID: generated.id, original: original, replacement: replacement, field: "profile",
                          change: .init(before: before.sorted(), after: generated.rules.sorted()))
        }
        try Self.validate(result, repositoryURL: plan.repositoryURL)
        return result
    }

    /// Every edited rule and baseline must still satisfy the checkout's own mSCP schemas.
    static func validate(_ contribution: CNSSIContributionPlan, repositoryURL: URL) throws {
        let schemas = CKRepository(rootPath: repositoryURL).schemaDirectory
        let rule = try JSONSchemaValidator(contentsOf: schemas.appendingPathComponent("mscp_rule.json"))
        let baseline = try JSONSchemaValidator(contentsOf: schemas.appendingPathComponent("mscp_baseline.json"))
        var diagnostics: [RepositoryDiagnostic] = []
        for change in contribution.edits.changes {
            let document = try YAMLValue.parse(String(decoding: change.replacement, as: UTF8.self))
            let validator = change.fields == ["profile"] ? baseline : rule
            diagnostics += validator.validate(document).map {
                RepositoryDiagnostic(path: change.url.lastPathComponent + $0.path, message: $0.message)
            }
        }
        guard diagnostics.isEmpty else { throw BaselineWorkflowError.invalidInputs(diagnostics) }
    }

    // MARK: Rules

    /// Upstream rule files for rules the plan's targets resolve. Fixed-section rules are left out, and so are
    /// rules without NIST 800-53r5 references, which no control mapping can evaluate; those are reported instead.
    static func managedRules(_ plan: CNSSIPlan) async throws -> (rules: [(String, URL)], unmappable: [String]) {
        let targets = Array(Set(plan.baselines.map(\.target)))
        let library = try await RuleLibraryWorkflow().load(repositoryURL: plan.repositoryURL, targets: targets)
        let enforceable = library.rules.filter { !unmanagedClassifications.contains($0.classification) }
        let mappable = Set(enforceable.filter { !$0.references(for: "800-53r5").isEmpty }.map(\.id))
        let unmappable = Set(enforceable.map(\.id)).subtracting(mappable).sorted()
        let navigator = ComplianceKit(repository: CKRepository(rootPath: plan.repositoryURL))
        let root = CKRepository(rootPath: plan.repositoryURL).rulesDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        var result: [(String, URL)] = []
        for id in mappable.sorted() {
            let url = try await navigator.sourceURL(forRule: id)
            guard url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(root) else { continue }
            result.append((id, url))
        }
        return (result, unmappable)
    }
}

/// Source edits plus a per-file summary for review and pull request descriptions.
public nonisolated struct CNSSIContributionPlan: Sendable {
    public struct Change: Sendable, Equatable {
        public var before: [String]
        public var after: [String]
        public var added: [String] { after.filter { !before.contains($0) } }
        public var removed: [String] { before.filter { !after.contains($0) } }
    }

    public struct Entry: Sendable {
        public var ruleID: String
        public var url: URL
        public var field: String
        public var change: Change
    }

    public private(set) var entries: [Entry] = []
    /// Rules left unchanged because they have no NIST 800-53r5 references to map.
    public var unmappableRules: [String] = []
    public private(set) var edits = SourceEditPlan(changes: [])

    mutating func append(url: URL, ruleID: String, original: Data?, replacement: String, field: String, change: Change) {
        entries.append(Entry(ruleID: ruleID, url: url, field: field, change: change))
        edits.changes.append(SourceFileChange(url: url, original: original, replacement: Data(replacement.utf8), fields: [field]))
        if let original { edits.inputHashes[url] = BaselineWorkflow.digest(original) }
    }

    public var isEmpty: Bool { entries.isEmpty }

    public func apply() throws { try edits.apply() }
}
