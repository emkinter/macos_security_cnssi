import Foundation

/// A CNSSI-1253 categorization: one impact level per security objective.
public nonisolated struct ImpactProfile: Hashable, Codable, Sendable {
    public var confidentiality: ImpactLevel
    public var integrity: ImpactLevel
    public var availability: ImpactLevel

    public init(confidentiality: ImpactLevel, integrity: ImpactLevel, availability: ImpactLevel) {
        self.confidentiality = confidentiality
        self.integrity = integrity
        self.availability = availability
    }

    public static func uniform(_ level: ImpactLevel) -> ImpactProfile {
        ImpactProfile(confidentiality: level, integrity: level, availability: level)
    }

    /// Parses `high`, or a mixed profile such as `c-high,i-moderate,a-low`.
    public init?(argument: String) {
        let text = argument.lowercased().trimmingCharacters(in: .whitespaces)
        if let level = ImpactLevel(rawValue: text) {
            self = .uniform(level)
            return
        }
        var levels: [SecurityObjective: ImpactLevel] = [:]
        for part in text.split(whereSeparator: { $0 == "," || $0 == "_" }) {
            let pieces = part.split(separator: "-", maxSplits: 1).map(String.init)
            guard pieces.count == 2,
                  let objective = SecurityObjective.allCases.first(where: { String($0.letter).lowercased() == pieces[0] || $0.rawValue == pieces[0] }),
                  let level = ImpactLevel(rawValue: pieces[1]), levels[objective] == nil else { return nil }
            levels[objective] = level
        }
        guard let confidentiality = levels[.confidentiality], let integrity = levels[.integrity],
              let availability = levels[.availability] else { return nil }
        self.init(confidentiality: confidentiality, integrity: integrity, availability: availability)
    }

    public subscript(objective: SecurityObjective) -> ImpactLevel {
        switch objective {
        case .confidentiality: confidentiality
        case .integrity: integrity
        case .availability: availability
        }
    }

    /// The three codes this profile selects, such as `[CH, IM, AL]`.
    public var codes: [CNSSICode] {
        SecurityObjective.allCases.map { CNSSICode(objective: $0, level: self[$0]) }
    }

    public var uniformLevel: ImpactLevel? {
        confidentiality == integrity && integrity == availability ? confidentiality : nil
    }

    public var name: String {
        if let uniformLevel { return uniformLevel.rawValue }
        return "c-\(confidentiality.rawValue)_i-\(integrity.rawValue)_a-\(availability.rawValue)"
    }

    /// The rule tag and baseline keyword, such as `cnssi-1253_high`.
    public var tag: String { "cnssi-1253_" + name }
}
