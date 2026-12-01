import Foundation
import ComplianceKitCore
import CNSSIWorkflow

/// The `cnssi-baseline-generator` and `cnssi-merge` interfaces, kept as deprecated aliases of `cnssi`.
@MainActor public enum LegacyCommandLine {
    public static func baselineGenerator(_ arguments: [String]) async throws {
        await CKLogger.shared.setDestinations([])
        guard let command = arguments.first, !["--help", "-h"].contains(command) else { print(help); return }
        let options = try Options(Array(arguments.dropFirst()))
        if options.help { print(help); return }
        warn("cnssi-baseline-generator is deprecated; use `cnssi plan`, `cnssi install` or `cnssi contribute`.")
        switch command {
        case "generate", "duplicates":
            let project = try options.url("--macos-security-cnssi")
            let aliases = ["sonoma": "14.0", "sequoia": "15.0", "tahoe": "26.0", "golden_gate": "27.0"]
            guard let version = options.values["--target-version"] ?? options.values["--branch-name"].flatMap({ aliases[$0] }),
                  MacOSVersion.from(versionString: version) != nil else {
                throw CNSSIError.invalidRequest("Specify --target-version, for example 27.0")
            }
            let level = options.values["--level"] ?? "high"
            let profiles: [ImpactProfile]
            if level == "all" { profiles = ImpactLevel.allCases.reversed().map(ImpactProfile.uniform) }
            else if let value = ImpactLevel(rawValue: level) { profiles = [.uniform(value)] }
            else { throw CNSSIError.invalidRequest("--level must be low, moderate, high or all") }
            let input = PlanningInput(project: project, repository: try options.url("--macos-security"),
                data: options.values["--data"].map(PlanningOptions.url) ?? project.appendingPathComponent("data/cnssi-1253_2022.12.22_csv"),
                targets: [RuleTarget(platform: .macOS, version: version)], profiles: profiles,
                curation: options.values["--curation"].map(PlanningOptions.url))
            try await PlanCommand.perform(input, output: options.values["--output"].map(PlanningOptions.url),
                                          write: options.apply && command == "generate")
        case "mapping":
            try await mapping(options)
        case "merge":
            try await applyOverlays(repository: options.url("--macos-security"), directory: options.url("--overlays"), apply: options.apply)
        default:
            throw CNSSIError.invalidRequest("Unknown command: \(command). Use --help.")
        }
    }

    public static func merge(_ arguments: [String]) async throws {
        await CKLogger.shared.setDestinations([])
        if arguments.isEmpty || arguments.contains("--help") {
            print("Usage: cnssi-merge <mscp-repository> <overlay-directory> [--apply]\nDeprecated: `cnssi install` writes to mSCP's custom/ folder instead of editing upstream rules.")
            return
        }
        guard (2...3).contains(arguments.count), arguments.count == 2 || arguments[2] == "--apply" else {
            throw CNSSIError.invalidRequest("Use cnssi-merge <mscp-repository> <overlay-directory> [--apply]")
        }
        warn("cnssi-merge is deprecated: it edits upstream rule files. Use `cnssi install` for custom/ or `cnssi contribute` for pull requests.")
        try await applyOverlays(repository: PlanningOptions.url(arguments[0]), directory: PlanningOptions.url(arguments[1]),
                                apply: arguments.count == 3)
    }

    private static func mapping(_ options: Options) async throws {
        guard let version = options.values["--target-version"].flatMap(MacOSVersion.from(versionString:)) else {
            throw CNSSIError.invalidRequest("Specify --target-version, for example 27.0")
        }
        let csv = try options.url("--csv")
        let curation = try options.values["--curation"].map { try CNSSICuration.load(PlanningOptions.url($0)) } ?? .empty
        let plan = try await BaselineWorkflow().plan(BaselineGenerationRequest(
            repositoryURL: options.url("--macos-security"), targetVersion: version,
            baselineID: "custom_mapping_macos_\(version.catalogueVersion)", framework: "cnssi-1253",
            title: "CNSSI custom mapping", description: "Single-objective mapping preview",
            mappingSources: [.init(id: csv.lastPathComponent, url: csv)],
            exclusions: curation.all.filter { !$0.value.included }.mapValues { $0.reason ?? "" }))
        print("Selected \(plan.baseline.rules.count) rules; \(plan.coverage.unmatchedControls.count) unmatched controls")
        plan.baseline.rules.forEach { print($0) }
        if options.apply { try plan.write(to: options.url("--output")) }
    }

    private static func applyOverlays(repository: URL, directory: URL, apply: Bool) async throws {
        let plan = try await OverlayWorkflow().plan(repositoryURL: repository, overlaysDirectory: directory)
        print("Validated \(plan.changes.count) changed rules")
        plan.changes.forEach { print($0.ruleID) }
        if apply { try plan.apply(); print("Applied overlays") }
        else { print("Preview only. Add --apply to update source rule files.") }
    }

    private static func warn(_ message: String) {
        FileHandle.standardError.write(Data("Warning: \(message)\n".utf8))
    }

    private struct Options {
        var values: [String: String] = [:]
        var apply = false
        var help = false

        init(_ arguments: [String]) throws {
            let known: Set = ["--macos-security", "--macos-security-cnssi", "--target-version", "--branch-name", "--data",
                              "--level", "--curation", "--output", "--csv", "--overlays"]
            var index = 0
            var dryRun = false
            while index < arguments.count {
                let argument = arguments[index]
                if argument == "--apply" { apply = true }
                else if argument == "--dry-run" { dryRun = true }
                else if ["--help", "-h"].contains(argument) { help = true }
                else {
                    guard known.contains(argument), index + 1 < arguments.count,
                          !arguments[index + 1].hasPrefix("--"), values[argument] == nil else {
                        throw CNSSIError.invalidRequest("Unknown, repeated or incomplete option: \(argument)")
                    }
                    index += 1
                    values[argument] = arguments[index]
                }
                index += 1
            }
            guard !(apply && dryRun) else { throw CNSSIError.invalidRequest("Choose --apply or --dry-run") }
        }

        func url(_ key: String) throws -> URL {
            guard let path = values[key], !path.isEmpty else { throw CNSSIError.invalidRequest("Missing \(key)") }
            return PlanningOptions.url(path)
        }
    }

    private static let help = """
    Deprecated alias of `cnssi`. Run `cnssi --help` for the current commands.
    Usage: cnssi-baseline-generator <generate|duplicates|mapping|merge> [options]
      generate     → cnssi plan (--apply → --write)
      duplicates   → cnssi plan (preview)
      mapping      single-CSV preview
      merge        edits upstream rules; prefer cnssi install
    Options: --macos-security, --macos-security-cnssi, --target-version, --branch-name, --level, --data,
             --curation, --output, --csv, --overlays, --apply, --dry-run
    """
}
