import Foundation
import CKData
import ComplianceKitCore

/// Reviewed decisions for one target release, scoped per impact level.
///
/// ```json
/// {
///   "version": "27.0",
///   "levels": {
///     "high": { "rule_id": { "included": false, "reason": "…" } },
///     "moderate": { "rule_id": { "included": true, "organizationDefinedValue": 15 } }
///   }
/// }
/// ```
///
/// The older flat format, `{ "rule_id": "reason" }`, is still read and applies to every level.
public nonisolated struct CNSSICuration: Codable, Equatable, Sendable {
    /// Optional release the decisions were reviewed for, such as `27.0`.
    public var version: String?
    public var levels: [ImpactLevel: [String: TailoringDecision]]
    /// Decisions for every level; level-specific decisions take precedence.
    public var all: [String: TailoringDecision]

    public init(version: String? = nil, levels: [ImpactLevel: [String: TailoringDecision]] = [:],
                all: [String: TailoringDecision] = [:]) {
        self.version = version
        self.levels = levels
        self.all = all
    }

    public static let empty = CNSSICuration()

    /// Decisions for a profile; a mixed profile uses its strictest level.
    public func decisions(for profile: ImpactProfile) -> [String: TailoringDecision] {
        let level = profile.uniformLevel ?? profile.codes.map(\.level).max() ?? .high
        return all.merging(levels[level] ?? [:]) { _, specific in specific }
    }

    /// Exclusions with their reasons, limited to the rules a target can select.
    public func exclusions(for profile: ImpactProfile, candidates: Set<String>) -> [String: String] {
        decisions(for: profile).reduce(into: [:]) { result, entry in
            guard entry.value.included == false, candidates.contains(entry.key) else { return }
            result[entry.key] = entry.value.reason ?? ""
        }
    }

    public func organizationDefinedValues(for profile: ImpactProfile) -> [String: YAMLValue] {
        decisions(for: profile).compactMapValues { $0.included ? $0.organizationDefinedValue : nil }
    }

    public func validate() throws {
        for (scope, decisions) in [("all", all)] + levels.map({ ($0.key.rawValue, $0.value) }) {
            for (id, decision) in decisions {
                if !decision.included, (decision.reason ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    throw CNSSIError.invalidData("Curation (\(scope)) excludes \(id) without a reason")
                }
                if decision.included, decision.organizationDefinedValue == nil {
                    throw CNSSIError.invalidData("Curation (\(scope)) entry \(id) neither excludes the rule nor sets a value")
                }
            }
        }
    }

    // MARK: Coding

    private enum CodingKeys: String, CodingKey { case version, levels, all }

    public init(from decoder: Decoder) throws {
        if let flat = try? decoder.singleValueContainer().decode([String: String].self) {
            self.init(all: flat.mapValues { TailoringDecision(included: false, reason: $0) })
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: [String: TailoringDecision]].self, forKey: .levels) ?? [:]
        var levels: [ImpactLevel: [String: TailoringDecision]] = [:]
        for (key, decisions) in raw {
            guard let level = ImpactLevel(rawValue: key) else {
                throw DecodingError.dataCorruptedError(forKey: .levels, in: container, debugDescription: "Unknown level \(key)")
            }
            levels[level] = decisions
        }
        self.init(version: try container.decodeIfPresent(String.self, forKey: .version), levels: levels,
                  all: try container.decodeIfPresent([String: TailoringDecision].self, forKey: .all) ?? [:])
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(version, forKey: .version)
        if !all.isEmpty { try container.encode(all, forKey: .all) }
        try container.encode(Dictionary(uniqueKeysWithValues: levels.map { ($0.key.rawValue, $0.value) }), forKey: .levels)
    }

    public static func load(_ url: URL) throws -> CNSSICuration {
        let curation = try JSONDecoder().decode(CNSSICuration.self, from: Data(contentsOf: url))
        try curation.validate()
        return curation
    }

    public func data() throws -> Data { try BaselineWorkflow.json(self) }
}
