import Foundation
import ComplianceKitCore
import CNSSIWorkflow

/// A Markdown summary of a contribution, suitable for a pull request description.
@MainActor struct CNSSIContributionReport {
    var title: String
    var plan: CNSSIPlan
    var contribution: CNSSIContributionPlan

    var footer: [String] {
        var lines = ["", "Rules in the Inherent, Permanent, Not Applicable and Supplemental sections keep their existing CNSSI tags."]
        if !contribution.unmappableRules.isEmpty {
            lines += ["", "These rules have no NIST 800-53r5 references, so no CNSSI-1253 mapping can evaluate them; they are unchanged:", ""]
            lines += contribution.unmappableRules.map { "- `\($0)`" }
        }
        return lines
    }

    var markdown: String {
        var lines = ["## \(title)", ""]
        let targets = Set(plan.baselines.map { "\($0.target.platform.rawValue) \($0.target.version)" }).sorted()
        let revision = plan.baselines.first?.generation.manifest.repositoryRevision.map { String($0.prefix(12)) } ?? "unknown"
        lines.append("Generated from the CNSSI-1253 control table (`\(String(plan.mappingDigest.prefix(12)))`) for \(targets.joined(separator: ", ")) at mSCP revision `\(revision)`.")
        let exclusions = plan.baselines.flatMap { baseline in
            baseline.generation.manifest.exclusions.map { "\(baseline.profile.tag): `\($0.key)` — \($0.value)" }
        }
        if !exclusions.isEmpty {
            lines += ["", "### Curation", ""] + Set(exclusions).sorted().map { "- \($0)" }
        }
        guard !contribution.isEmpty else {
            return (lines + ["", "No changes are needed."] + footer).joined(separator: "\n")
        }
        let byField = Dictionary(grouping: contribution.entries, by: \.field)
        for field in byField.keys.sorted() {
            let entries = byField[field]!.sorted { $0.ruleID < $1.ruleID }
            lines += ["", "### `\(field)` (\(entries.count) files)", ""]
            if field == "profile" {
                for entry in entries {
                    lines.append("- `\(entry.ruleID)`: \(entry.change.after.count) rules (+\(entry.change.added.count), −\(entry.change.removed.count))")
                    for id in entry.change.added { lines.append("  - added `\(id)`") }
                    for id in entry.change.removed { lines.append("  - removed `\(id)`") }
                }
            } else {
                for entry in entries {
                    var parts: [String] = []
                    if !entry.change.added.isEmpty { parts.append("+" + entry.change.added.joined(separator: ", +")) }
                    if !entry.change.removed.isEmpty { parts.append("−" + entry.change.removed.joined(separator: ", −")) }
                    lines.append("- `\(entry.ruleID)`: \(parts.joined(separator: "; "))")
                }
            }
        }
        return (lines + footer).joined(separator: "\n")
    }
}
