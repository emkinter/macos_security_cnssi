import Foundation
import Testing
import CKData
import ComplianceKitCore
@testable import CNSSIWorkflow

@Suite struct MSCPSourceEditorTests {
    static let rule = """
    id: example_rule
    title: Example
    discussion: |
      Text with tags: and references: inside a block scalar.
    references:
      nist:
        800-53r5:
          - AC-2
      disa:
        cci:
          - CCI-000001
    platforms:
      macOS:
        '27.0': {}
    tags:
      - 800-53r5_low
      - cnssi-1253_high
    mobileconfig_info:
      - PayloadType: com.apple.example

    """

    let editor = MSCPSourceEditor()

    @Test func appendsAndRemovesTagsInPlace() throws {
        let result = try editor.settingList(["800-53r5_low", "cnssi-1253_low"], at: ["tags"], in: Self.rule, preservingOrder: true)
        #expect(result.contains("tags:\n  - 800-53r5_low\n  - cnssi-1253_low\nmobileconfig_info:"))
        #expect(Self.changedLines(Self.rule, result) == 2)
    }

    @Test func addsCNSSReferencesAtTheEndOfReferences() throws {
        let result = try editor.settingList(["CH", "IH"], at: CNSSIContribution.referencePath, in: Self.rule)
        #expect(result.contains("      - CCI-000001\n  cnss:\n    cnssi-1253:\n      - CH\n      - IH\nplatforms:"))
        #expect(try editor.list(at: CNSSIContribution.referencePath, in: result) == ["CH", "IH"])
        #expect(Self.changedLines(Self.rule, result) == 4)
    }

    @Test func replacesAndRemovesCNSSReferences() throws {
        let added = try editor.settingList(["CH", "IH"], at: CNSSIContribution.referencePath, in: Self.rule)
        let updated = try editor.settingList(["CH", "CM", "IH"], at: CNSSIContribution.referencePath, in: added)
        #expect(try editor.list(at: CNSSIContribution.referencePath, in: updated) == ["CH", "CM", "IH"])
        let removed = try editor.settingList([], at: CNSSIContribution.referencePath, in: updated)
        #expect(removed == Self.rule)
    }

    @Test func insertsMissingTagsBeforeLaterKeys() throws {
        let untagged = Self.rule.replacingOccurrences(of: "tags:\n  - 800-53r5_low\n  - cnssi-1253_high\n", with: "")
        let result = try editor.settingList(["cnssi-1253_low"], at: ["tags"], in: untagged, insertingBefore: ["mobileconfig_info"])
        #expect(result.contains("'27.0': {}\ntags:\n  - cnssi-1253_low\nmobileconfig_info:"))
    }

    @Test func leavesUnchangedSourcesByteForByte() throws {
        let same = try editor.settingList(["800-53r5_low", "cnssi-1253_high"], at: ["tags"], in: Self.rule, preservingOrder: true)
        #expect(same == Self.rule)
    }

    @Test func refusesInlineValues() {
        let flow = "id: x\ntags: [a, b]\n"
        #expect(throws: MSCPSourceEditError.self) { try editor.settingList(["a"], at: ["tags"], in: flow) }
    }

    @Test func quotesOnlyWhenNeeded() {
        #expect(MSCPSourceEditor.scalar("Operating System") == "Operating System")
        #expect(MSCPSourceEditor.scalar("27.0") == "'27.0'")
        #expect(MSCPSourceEditor.scalar("yes") == "'yes'")
        #expect(MSCPSourceEditor.scalar("a: b") == "'a: b'")
    }

    @Test func replacesOnlyTheBaselineProfile() throws {
        let source = """
        ---
        title: 'macOS 27.0: Security Configuration - cnssi-1253_low'
        description: |-
          Line one.
        parent_values: recommended
        platform:
          os: macOS
          version: 27.0
        profile:
          - section: Auditing
            rules:
              - audit_old

        """
        let baseline = Baseline(id: "cnssi-1253_low_macos_27.0", title: "t", description: "d", rules: ["audit_new", "os_x"],
            sections: [.init(section: "Auditing", rules: ["audit_new"]), .init(section: "Operating System", rules: ["os_x"])])
        let result = try MSCPBaselineRenderer().replacingProfile(of: source, with: baseline)
        #expect(result.hasPrefix(source.components(separatedBy: "profile:")[0]))
        #expect(result.hasSuffix("  - section: Operating System\n    rules:\n      - os_x\n"))
        let document = MSCPBaselineRenderer().document(for: baseline)
        #expect(try YAMLValue.parse(document)["profile"]?.array?.count == 2)
    }

    static func changedLines(_ before: String, _ after: String) -> Int {
        let old = before.components(separatedBy: "\n"), new = after.components(separatedBy: "\n")
        return new.difference(from: old).count
    }
}
