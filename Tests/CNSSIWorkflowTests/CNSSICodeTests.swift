import Testing
@testable import CNSSIWorkflow

@Suite struct CNSSICodeTests {
    @Test func codesUseReferenceOrder() {
        #expect(CNSSICode.allCases.map(\.rawValue) == ["CH", "CM", "CL", "IH", "IM", "IL", "AH", "AM", "AL"])
        #expect([CNSSICode(rawValue: "AL")!, CNSSICode(rawValue: "CH")!, CNSSICode(rawValue: "IM")!].sorted().map(\.rawValue) == ["CH", "IM", "AL"])
    }

    @Test(arguments: ["ch", " IH ", "al"])
    func parsesCodesLeniently(_ text: String) {
        #expect(CNSSICode(rawValue: text) != nil)
    }

    @Test(arguments: ["", "C", "CX", "XH", "CHH"])
    func rejectsUnknownCodes(_ text: String) {
        #expect(CNSSICode(rawValue: text) == nil)
    }

    @Test func uniformProfileNamesMatchUpstreamTags() {
        let profile = ImpactProfile.uniform(.moderate)
        #expect(profile.tag == "cnssi-1253_moderate")
        #expect(profile.codes.map(\.rawValue) == ["CM", "IM", "AM"])
        #expect(profile.uniformLevel == .moderate)
    }

    @Test func parsesMixedProfiles() throws {
        let profile = try #require(ImpactProfile(argument: "c-high,i-moderate,a-low"))
        #expect(profile.codes.map(\.rawValue) == ["CH", "IM", "AL"])
        #expect(profile.tag == "cnssi-1253_c-high_i-moderate_a-low")
        #expect(ImpactProfile(argument: "c-high_i-moderate_a-low") == profile)
        #expect(ImpactProfile(argument: "high") == .uniform(.high))
        #expect(ImpactProfile(argument: "c-high,i-moderate") == nil)
        #expect(ImpactProfile(argument: "c-high,c-low,a-low") == nil)
    }

    @Test func classifiesUnmatchedControls() {
        #expect(ControlAssessment(control: "AC-1") == .policyAndProcedures)
        #expect(ControlAssessment(control: "SI-1(1)") == .policyAndProcedures)
        #expect(ControlAssessment(control: "AC-11") == .noRule)
        #expect(ControlAssessment(control: "AC-2(1)") == .noRule)
    }
}
