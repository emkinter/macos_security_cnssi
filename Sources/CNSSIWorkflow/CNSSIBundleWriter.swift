import Foundation
import CKData
import ComplianceKitCore

/// Writes validated bundles into the CNSSI project without ever replacing existing output.
///
/// Each bundle contains ComplianceKit's `baselines/`, `rules/`, `coverage.json` and `manifest.json`,
/// plus `cnssi.json`. The manifest's repository path is stored relative to the project so bundles
/// are reproducible on any machine.
public struct CNSSIBundleWriter {
    public var projectDirectory: URL

    public init(projectDirectory: URL) {
        self.projectDirectory = projectDirectory.standardizedFileURL
    }

    /// `builds/<platform>_<version>_cnssi-1253/<tag>` unless a parent is given.
    public func destination(for plan: CNSSIBaselinePlan, parent: URL? = nil) -> URL {
        let base = parent ?? projectDirectory.appendingPathComponent("builds").appendingPathComponent(CNSSIWorkflow.buildFolderName(for: plan.target))
        return base.appendingPathComponent(plan.profile.tag)
    }

    /// Checks every bundle before the first one is written.
    public func preflight(_ plan: CNSSIPlan, parent: URL? = nil) throws -> [(CNSSIBaselinePlan, URL)] {
        try plan.requireCurated()
        let pairs = plan.baselines.map { ($0, destination(for: $0, parent: parent)) }
        for (_, url) in pairs where FileManager.default.fileExists(atPath: url.path) {
            throw BaselineWorkflowError.outputExists(url.path)
        }
        guard Set(pairs.map(\.1.path)).count == pairs.count else {
            throw CNSSIError.invalidRequest("Two planned bundles would share one destination")
        }
        return pairs
    }

    public func write(_ plan: CNSSIPlan, parent: URL? = nil) throws -> [CNSSIGenerationSummary] {
        let pairs = try preflight(plan, parent: parent)
        return try pairs.map { try write($0.0, to: $0.1, mappingDigest: plan.mappingDigest, curation: plan.curation) }
    }

    func write(_ plan: CNSSIBaselinePlan, to destination: URL, mappingDigest: String, curation: CNSSICuration) throws -> CNSSIGenerationSummary {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try plan.generation.write(to: destination)

        var manifest = plan.generation.manifest
        manifest.repositoryPath = Self.relativePath(from: projectDirectory, to: URL(fileURLWithPath: manifest.repositoryPath))
        try BaselineWorkflow.json(manifest).write(to: destination.appendingPathComponent("manifest.json"), options: .atomic)

        let coverageURL = destination.appendingPathComponent("coverage.json")
        var coverage = try JSONDecoder().decode(YAMLValue.self, from: Data(contentsOf: coverageURL)).object ?? [:]
        coverage["unmatchedControlAssessments"] = .mapping(plan.unmatchedControls.mapValues { .string($0.rawValue) })
        try BaselineWorkflow.json(YAMLValue.mapping(coverage)).write(to: coverageURL, options: .atomic)

        for overlay in plan.generation.overlays {
            guard let value = plan.organizationDefinedValues[overlay.ruleID] else { continue }
            let url = destination.appendingPathComponent(overlay.relativePath)
            let document = try YAMLValue.parse(String(contentsOf: url, encoding: .utf8))
                .merging(.mapping(["odv": .mapping(["custom": value])]))
            try Data(document.yaml().utf8).write(to: url, options: .atomic)
        }

        let summary = try CNSSIGenerationSummary(plan: plan, mappingDigest: mappingDigest, curation: curation,
            outputPath: Self.relativePath(from: projectDirectory, to: destination), manifest: manifest)
        try summary.data().write(to: destination.appendingPathComponent(CNSSIGenerationSummary.filename), options: .atomic)
        return summary
    }

    /// A `../`-style path when both URLs share an ancestor, otherwise the absolute path.
    public static func relativePath(from base: URL, to target: URL) -> String {
        let from = base.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let to = target.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        var common = 0
        while common < min(from.count, to.count), from[common] == to[common] { common += 1 }
        guard common > 1 else { return target.standardizedFileURL.path }
        let path = Array(repeating: "..", count: from.count - common) + to[common...]
        return path.isEmpty ? "." : path.joined(separator: "/")
    }
}
