import Foundation
import CKData
import ComplianceKitCore

/// Writes baselines in the upstream mSCP file style.
public nonisolated struct MSCPBaselineRenderer {
    public init() {}

    public func profileLines(for baseline: Baseline) -> [String] {
        var lines = ["profile:"]
        for section in baseline.sections where !section.rules.isEmpty {
            lines.append("  - section: \(MSCPSourceEditor.scalar(section.section))")
            lines.append("    rules:")
            lines += section.rules.map { "      - \($0)" }
        }
        return lines
    }

    /// Replaces only the `profile:` block, keeping the title, description and authors byte for byte.
    public func replacingProfile(of source: String, with baseline: Baseline) throws -> String {
        var lines = source.components(separatedBy: "\n")
        guard let block = try MSCPSourceEditor().find(path: ["profile"], in: lines) else {
            throw MSCPSourceEditError.unsupported("Baseline has no profile block")
        }
        lines.replaceSubrange(block.keyLine ..< block.end, with: profileLines(for: baseline))
        let result = lines.joined(separator: "\n")
        var expected = try YAMLValue.parse(source).object ?? [:]
        expected["profile"] = try YAMLValue.parse(profileLines(for: baseline).joined(separator: "\n"))["profile"]
        guard try YAMLValue.parse(result) == .mapping(expected) else {
            throw MSCPSourceEditError.unsupported("Replacing the profile would change other baseline fields")
        }
        return result
    }

    /// A complete baseline file for a release that has none yet.
    public func document(for baseline: Baseline) -> String {
        var lines = ["---", "title: \(Self.quoted(baseline.title))", "description: |-"]
        lines += baseline.description.components(separatedBy: "\n").map { $0.isEmpty ? "" : "  " + $0 }
        if let authors = baseline.authorRecords, !authors.isEmpty {
            lines.append("authors:")
            for author in authors {
                lines.append("  - name: \(MSCPSourceEditor.scalar(author.name))")
                lines.append("    organization: \(author.organization.isEmpty ? "''" : MSCPSourceEditor.scalar(author.organization))")
            }
        }
        lines.append("parent_values: \(baseline.parent ?? "recommended")")
        if let platform = baseline.platform {
            lines += ["platform:", "  os: \(platform.os)", "  version: \(platform.version)"]
        }
        lines += profileLines(for: baseline)
        return lines.joined(separator: "\n") + "\n"
    }

    static func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "''") + "'" }
}
