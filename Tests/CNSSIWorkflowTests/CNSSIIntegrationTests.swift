import Foundation
import Testing
import ComplianceKitCore
import ComplianceKitPersistence
@testable import CNSSIWorkflow

/// Runs against the sibling `macos_security` checkout when it is present. Nothing in it is changed.
private nonisolated let siblingRepository = CNSSIMappingTableTests.project.deletingLastPathComponent().appendingPathComponent("macos_security")
private nonisolated let siblingRepositoryAvailable = FileManager.default.fileExists(atPath: siblingRepository.appendingPathComponent("src/mscp/data/rules").path)

@Suite(.serialized, .enabled(if: siblingRepositoryAvailable, "Needs a sibling macos_security checkout"))
struct CNSSIIntegrationTests {
    static let project = CNSSIMappingTableTests.project
    static let repository = siblingRepository

    static func request(targets: [RuleTarget] = [RuleTarget(platform: .macOS, version: "27.0")],
                        profiles: [ImpactProfile] = ImpactLevel.allCases.map(ImpactProfile.uniform),
                        curated: Bool = true) throws -> CNSSIPlanRequest {
        CNSSIPlanRequest(repositoryURL: repository, dataDirectory: CNSSIMappingTableTests.data, targets: targets, profiles: profiles,
            curation: curated ? try CNSSICuration.load(project.appendingPathComponent("curation/cnssi-1253_27.0.json")) : .empty)
    }

    @Test func uncuratedSmartcardVariantsBlockWriting() async throws {
        let plan = try await CNSSIWorkflow().plan(Self.request(profiles: [.uniform(.high)], curated: false))
        defer { plan.discard() }
        #expect(plan.baselines[0].conflicts.contains(["auth_smartcard_certificate_trust_enforce_high", "auth_smartcard_certificate_trust_enforce_moderate"]))
        #expect(throws: CNSSIError.self) { try plan.requireCurated() }
    }

    @Test func curatedPlansSelectOneVariantPerLevel() async throws {
        let plan = try await CNSSIWorkflow().plan(Self.request())
        defer { plan.discard() }
        try plan.requireCurated()
        let rules = Dictionary(uniqueKeysWithValues: plan.baselines.map { ($0.profile.uniformLevel!, Set($0.generation.baseline.rules)) })
        #expect(rules[.high]?.contains("auth_smartcard_certificate_trust_enforce_high") == true)
        #expect(rules[.moderate]?.contains("auth_smartcard_certificate_trust_enforce_moderate") == true)
        #expect(rules[.low]?.contains("auth_smartcard_certificate_trust_enforce_high") == false)
        let codes = plan.codesByRule["auth_smartcard_certificate_trust_enforce_high"] ?? []
        #expect(codes.allSatisfy { $0.level == .high })
        #expect(plan.baselines.allSatisfy { $0.unmatchedControls["AC-1"] == .policyAndProcedures })
    }

    @Test func writesReproducibleBundlesAndHistory() async throws {
        let plan = try await CNSSIWorkflow().plan(Self.request(profiles: [.uniform(.high)]))
        defer { plan.discard() }
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("cnssi-bundles-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: output) }
        let writer = CNSSIBundleWriter(projectDirectory: Self.project)
        let summaries = try writer.write(plan, parent: output)
        let bundle = output.appendingPathComponent("cnssi-1253_high")
        for name in ["manifest.json", "coverage.json", CNSSIGenerationSummary.filename, "baselines/cnssi-1253_high_macos_27.0.yaml"] {
            #expect(FileManager.default.fileExists(atPath: bundle.appendingPathComponent(name).path), "\(name)")
        }
        let manifest = try JSONDecoder().decode(GenerationManifest.self, from: Data(contentsOf: bundle.appendingPathComponent("manifest.json")))
        #expect(manifest.repositoryPath == "../macos_security")
        #expect(throws: (any Error).self) { try writer.write(plan, parent: output) }

        let history = CNSSIHistory(store: try ComplianceStore(inMemory: true))
        try history.record(summaries[0])
        var changed = summaries[0]
        changed.ruleIDs.removeLast()
        try history.record(changed)
        let entries = try history.entries()
        #expect(entries.count == 2)
        let diff = CNSSIGenerationDiff(from: try #require(entries[1].summary), to: try #require(entries[0].summary))
        #expect(diff.removedRules.count == 1 || diff.addedRules.count == 1)
    }

    @Test func contributionsPlanEditsWithoutTouchingTheCheckout() async throws {
        let rule = Self.repository.appendingPathComponent("src/mscp/data/rules/auth/auth_smartcard_certificate_trust_enforce_high.yaml")
        let before = try Data(contentsOf: rule)
        let plan = try await CNSSIWorkflow().plan(Self.request(targets: [.init(platform: .macOS, version: "27.0"),
                                                                         .init(platform: .iOS, version: "27.0")]))
        defer { plan.discard() }
        let references = try await CNSSIContribution().referencesPlan(plan)
        #expect(!references.isEmpty)
        let onlyCH = try await CNSSIContribution().referencesPlan(plan, only: [CNSSICode(rawValue: "CH")!])
        #expect(onlyCH.entries.allSatisfy { $0.change.after.allSatisfy { $0 == "CH" } })
        for change in references.edits.changes {
            let text = String(decoding: change.replacement, as: UTF8.self)
            let original = String(decoding: try #require(change.original), as: UTF8.self)
            #expect(text.components(separatedBy: "\n").difference(from: original.components(separatedBy: "\n")).removals.isEmpty,
                    "\(change.url.lastPathComponent) should only gain lines")
        }
        let baseline = try await CNSSIContribution().baselinePlan(plan)
        #expect(baseline.entries.contains { $0.ruleID == "auth_smartcard_certificate_trust_enforce_high" && $0.change.removed == ["cnssi-1253_moderate", "cnssi-1253_low"] })
        #expect(baseline.unmappableRules.contains("os_password_autofill_disable"))
        #expect(try Data(contentsOf: rule) == before)
    }
}
