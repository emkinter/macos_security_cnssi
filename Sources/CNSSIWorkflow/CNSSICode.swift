import Foundation

/// One CNSSI-1253 objective/impact pair, such as `CH` (confidentiality high).
/// The raw value is the code written to `references.cnss.cnssi-1253` and to mapping CSVs.
public nonisolated struct CNSSICode: Hashable, Codable, Sendable, Comparable, CustomStringConvertible {
    public var objective: SecurityObjective
    public var level: ImpactLevel

    public init(objective: SecurityObjective, level: ImpactLevel) {
        self.objective = objective
        self.level = level
    }

    public init?(rawValue: String) {
        let text = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard text.count == 2,
              let objective = SecurityObjective.allCases.first(where: { $0.letter == text.first }),
              let level = ImpactLevel.allCases.first(where: { $0.letter == text.last }) else { return nil }
        self.init(objective: objective, level: level)
    }

    public var rawValue: String { "\(objective.letter)\(level.letter)" }
    public var description: String { rawValue }

    /// CH, CM, CL, IH, IM, IL, AH, AM, AL — the order used in rule references and commits.
    public static let allCases: [CNSSICode] = SecurityObjective.allCases.flatMap { objective in
        ImpactLevel.allCases.reversed().map { CNSSICode(objective: objective, level: $0) }
    }

    public static func < (lhs: CNSSICode, rhs: CNSSICode) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let code = CNSSICode(rawValue: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unknown CNSSI-1253 code: \(text)"))
        }
        self = code
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// The FIPS 199 security objectives CNSSI-1253 categorizes independently.
public nonisolated enum SecurityObjective: String, Codable, Sendable, CaseIterable {
    case confidentiality, integrity, availability

    public var letter: Character {
        switch self {
        case .confidentiality: "C"
        case .integrity: "I"
        case .availability: "A"
        }
    }
}

public nonisolated enum ImpactLevel: String, Codable, Sendable, CaseIterable, Comparable {
    case low, moderate, high

    public var letter: Character {
        switch self {
        case .low: "L"
        case .moderate: "M"
        case .high: "H"
        }
    }

    /// The rule tag and baseline keyword for a uniform profile, such as `cnssi-1253_high`.
    public var tag: String { "cnssi-1253_\(rawValue)" }

    public static func < (lhs: ImpactLevel, rhs: ImpactLevel) -> Bool {
        (allCases.firstIndex(of: lhs) ?? 0) < (allCases.firstIndex(of: rhs) ?? 0)
    }
}
