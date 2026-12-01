import Foundation
import ArgumentParser
import ComplianceKitCore
import CNSSIWorkflow

/// Inputs shared by every planning command.
struct PlanningOptions: ParsableArguments {
    @Option(name: .customLong("macos-security"), help: "mSCP checkout (default: ../macos_security next to the project).")
    var repository: String?

    @Option(name: .customLong("project"), help: "macos_security_cnssi checkout (default: current directory).")
    var project: String = "."

    @Option(name: .customLong("version"), help: "Target OS release, such as 27.0.")
    var version: String

    @Option(name: .customLong("platform"), help: "macOS, iOS or visionOS. Repeat for several.")
    var platforms: [String] = []

    @Option(name: .customLong("level"), help: "low, moderate, high or all. Repeat for several (default: all).")
    var levels: [String] = []

    @Option(name: .customLong("profile"), help: "Mixed categorization, such as c-high,i-moderate,a-low. Repeatable.")
    var profiles: [String] = []

    @Option(name: .customLong("data"), help: "Mapping directory (default: data/cnssi-1253_2022.12.22_csv).")
    var data: String?

    @Option(name: .customLong("curation"), help: "Curation JSON (default: curation/cnssi-1253_<version>.json when present).")
    var curation: String?

    @Flag(name: .customLong("no-curation"), help: "Ignore the default curation file.")
    var noCuration = false

    func resolve(defaultPlatforms: [ContentPlatform] = [.macOS]) throws -> PlanningInput {
        let project = Self.url(project)
        let repository = repository.map(Self.url) ?? project.deletingLastPathComponent().appendingPathComponent("macos_security")
        guard MacOSVersion.from(versionString: version) != nil else { throw ValidationError("Invalid --version \(version)") }
        let platforms = try platforms.isEmpty ? defaultPlatforms : platforms.map {
            guard let platform = ContentPlatform(name: $0), [.macOS, .iOS, .visionOS].contains(platform) else {
                throw ValidationError("--platform must be macOS, iOS or visionOS")
            }
            return platform
        }
        var selected: [ImpactProfile] = []
        for level in levels.isEmpty && profiles.isEmpty ? ["all"] : levels {
            if level == "all" { selected += ImpactLevel.allCases.reversed().map(ImpactProfile.uniform) }
            else if let value = ImpactLevel(rawValue: level) { selected.append(.uniform(value)) }
            else { throw ValidationError("--level must be low, moderate, high or all") }
        }
        for text in profiles {
            guard let profile = ImpactProfile(argument: text) else {
                throw ValidationError("--profile expects c-<level>,i-<level>,a-<level>, such as c-high,i-moderate,a-low")
            }
            selected.append(profile)
        }
        var unique: [ImpactProfile] = []
        for profile in selected where !unique.contains(profile) { unique.append(profile) }
        let defaultCuration = project.appendingPathComponent("curation/cnssi-1253_\(RuleTarget.wireVersion(version)).json")
        let curationURL = noCuration ? nil : curation.map(Self.url)
            ?? (FileManager.default.fileExists(atPath: defaultCuration.path) ? defaultCuration : nil)
        return PlanningInput(project: project, repository: repository,
            data: data.map(Self.url) ?? project.appendingPathComponent("data/cnssi-1253_2022.12.22_csv"),
            targets: Array(Set(platforms)).sorted { $0.rawValue < $1.rawValue }.map { RuleTarget(platform: $0, version: version) },
            profiles: unique, curation: curationURL)
    }

    static func url(_ path: String) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return URL(fileURLWithPath: expanded, relativeTo: base).standardizedFileURL
    }
}

/// Resolved planning inputs, safe to hand to the main actor.
struct PlanningInput: Sendable {
    var project: URL
    var repository: URL
    var data: URL
    var targets: [RuleTarget]
    var profiles: [ImpactProfile]
    var curation: URL?
}
