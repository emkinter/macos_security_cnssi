import Foundation
import Testing
import CKData
import ComplianceKitCore
@testable import CNSSIWorkflow

@Suite struct CNSSICurationTests {
    @Test func readsTheLegacyFlatFormatForEveryLevel() throws {
        let curation = try JSONDecoder().decode(CNSSICuration.self, from: Data(#"{"rule_a": "Conflicts with rule_b"}"#.utf8))
        for level in ImpactLevel.allCases {
            #expect(curation.exclusions(for: .uniform(level), candidates: ["rule_a"]) == ["rule_a": "Conflicts with rule_b"])
        }
    }

    @Test func levelDecisionsOverrideSharedOnes() throws {
        let json = #"""
        {"version": "27.0",
         "all": {"rule_a": {"included": false, "reason": "shared"}},
         "levels": {"high": {"rule_a": {"included": true, "organizationDefinedValue": 15},
                             "rule_b": {"included": false, "reason": "high only"}}}}
        """#
        let curation = try JSONDecoder().decode(CNSSICuration.self, from: Data(json.utf8))
        try curation.validate()
        #expect(curation.exclusions(for: .uniform(.high), candidates: ["rule_a", "rule_b"]) == ["rule_b": "high only"])
        #expect(curation.exclusions(for: .uniform(.low), candidates: ["rule_a", "rule_b"]) == ["rule_a": "shared"])
        #expect(curation.organizationDefinedValues(for: .uniform(.high)) == ["rule_a": .integer(15)])
    }

    @Test func exclusionsOnlyCoverRulesTheTargetCanSelect() {
        let curation = CNSSICuration(levels: [.high: ["mac_only": TailoringDecision(included: false, reason: "variant")]])
        #expect(curation.exclusions(for: .uniform(.high), candidates: ["other"]).isEmpty)
    }

    @Test func rejectsExclusionsWithoutReasons() {
        let curation = CNSSICuration(levels: [.low: ["rule": TailoringDecision(included: false, reason: "  ")]])
        #expect(throws: CNSSIError.self) { try curation.validate() }
        let empty = CNSSICuration(levels: [.low: ["rule": TailoringDecision()]])
        #expect(throws: CNSSIError.self) { try empty.validate() }
    }

    @Test func projectCurationCoversEveryLevel() throws {
        let url = CNSSIMappingTableTests.project.appendingPathComponent("curation/cnssi-1253_27.0.json")
        let curation = try CNSSICuration.load(url)
        #expect(Set(curation.levels.keys) == Set(ImpactLevel.allCases))
        let roundTrip = try JSONDecoder().decode(CNSSICuration.self, from: curation.data())
        #expect(roundTrip == curation)
    }
}
