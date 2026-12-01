import Foundation
import CKData
import ComplianceKitCore

/// Plans CNSSI-1253 baselines for any set of targets and impact profiles.
///
/// CNSSI policy lives here: which mapping inputs a profile uses, how codes are derived,
/// and which rule variants need curation. Resolution, matching, validation and provenance
/// are delegated to ComplianceKit's `BaselineWorkflow`.
public struct CNSSIWorkflow {
    public init() {}

    public func plan(_ request: CNSSIPlanRequest) async throws -> CNSSIPlan {
        guard !request.targets.isEmpty, !request.profiles.isEmpty else {
            throw CNSSIError.invalidRequest("Choose at least one target and one impact profile")
        }
        try request.curation.validate()
        let table = try CNSSIMappingTable.load(directory: request.dataDirectory)
        let library = try await RuleLibraryWorkflow().load(repositoryURL: request.repositoryURL, targets: request.targets,
                                                           customDirectory: request.customDirectory)
        let candidates = Dictionary(grouping: library.rules, by: \.target).mapValues { Set($0.map(\.id)) }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("cnssi-\(UUID().uuidString)")
        var baselines: [CNSSIBaselinePlan] = []
        do {
            for target in request.targets {
                guard let version = MacOSVersion.from(versionString: target.version) else {
                    throw CNSSIError.invalidRequest("Invalid target version \(target.version)")
                }
                for profile in request.profiles {
                    let inputs = try CNSSIMappingInputs.prepare(table: table, dataDirectory: request.dataDirectory,
                                                                profile: profile, scratch: scratch)
                    let exclusions = request.curation.exclusions(for: profile, candidates: candidates[target] ?? [])
                    let generation = try await BaselineWorkflow().plan(BaselineGenerationRequest(
                        repositoryURL: request.repositoryURL, targetVersion: version,
                        baselineID: Self.baselineID(profile: profile, target: target), baselineTag: profile.tag,
                        framework: "cnssi-1253", title: Self.title(profile: profile, target: target),
                        description: Self.description(profile: profile, target: target),
                        mappingSources: inputs.sources, exclusions: exclusions,
                        targetPlatform: target.platform, customDirectory: request.customDirectory))
                    let values = request.curation.organizationDefinedValues(for: profile)
                        .filter { generation.baseline.rules.contains($0.key) }
                    baselines.append(CNSSIBaselinePlan(target: target, profile: profile, generation: generation,
                        conflicts: await Self.conflicts(in: generation.baseline), organizationDefinedValues: values))
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
        return CNSSIPlan(repositoryURL: request.repositoryURL, dataDirectory: request.dataDirectory,
                         mappingDigest: table.digest, curation: request.curation, baselines: baselines, scratchDirectory: scratch)
    }

    // MARK: Naming

    public static func baselineID(profile: ImpactProfile, target: RuleTarget) -> String {
        "\(profile.tag)_\(target.platform.metadataKey)_\(target.version)"
    }

    /// Matches the upstream mSCP title style, such as `macOS 27.0: Security Configuration - cnssi-1253_high`.
    public static func title(profile: ImpactProfile, target: RuleTarget) -> String {
        "\(target.platform.rawValue) \(target.version): Security Configuration - \(profile.tag)"
    }

    public static func description(profile: ImpactProfile, target: RuleTarget) -> String {
        """
        This guide describes the actions to take when securing a \(target.platform.rawValue) \(target.version) system against the \(profile.tag) security benchmark.

        Information System Security Officers and benchmark creators can use this catalog of settings in order to assist them in security benchmark creation. This list is a catalog, not a checklist or benchmark, and satisfaction of every item is not likely to be possible or sensible in many operational scenarios.
        """
    }

    /// The default bundle folder, such as `builds/macos_27.0_cnssi-1253`.
    public static func buildFolderName(for target: RuleTarget) -> String {
        "\(target.platform.metadataKey)_\(target.version)_cnssi-1253"
    }

    /// Groups of selected rules that are variants of one setting, such as `…_high` and `…_moderate`.
    static func conflicts(in baseline: Baseline) async -> [[String]] {
        let options = DuplicateDetector.DetectionOptions(detectSuffixVariants: true, detectLevelVariants: false,
                                                         detectVersionVariants: false)
        let report = await DuplicateDetector().detectDuplicates(in: [baseline], options: options)
        let selected = Set(baseline.rules)
        return report.duplicateSets.map { $0.allIds.filter(selected.contains).sorted() }
            .filter { $0.count > 1 }.sorted { $0[0] < $1[0] }
    }
}

public nonisolated struct CNSSIPlanRequest: Sendable {
    public var repositoryURL: URL
    public var dataDirectory: URL
    public var targets: [RuleTarget]
    public var profiles: [ImpactProfile]
    public var curation: CNSSICuration
    public var customDirectory: URL?

    public init(repositoryURL: URL, dataDirectory: URL, targets: [RuleTarget], profiles: [ImpactProfile],
                curation: CNSSICuration = .empty, customDirectory: URL? = nil) {
        self.repositoryURL = repositoryURL
        self.dataDirectory = dataDirectory
        self.targets = targets
        self.profiles = profiles
        self.curation = curation
        self.customDirectory = customDirectory
    }
}
