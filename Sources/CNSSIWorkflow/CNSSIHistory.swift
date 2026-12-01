import Foundation
import SwiftData
import ComplianceKitCore
import ComplianceKitPersistence

/// Local generation history, stored with SwiftData in `.compliancekit/history.store`.
public final class CNSSIHistory {
    public let store: ComplianceStore

    public init(projectDirectory: URL) throws {
        let url = projectDirectory.appendingPathComponent(".compliancekit/history.store")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        store = try ComplianceStore(url: url)
    }

    public init(store: ComplianceStore) {
        self.store = store
    }

    public func record(_ summary: CNSSIGenerationSummary) throws {
        try store.recordGeneration(baselineID: summary.baselineID, manifest: summary.data(), outputPath: summary.outputPath)
    }

    /// Newest first.
    public func entries(baselineID: String? = nil) throws -> [CNSSIHistoryEntry] {
        try store.generations()
            .filter { baselineID == nil || $0.baselineID == baselineID }
            .map(CNSSIHistoryEntry.init)
    }

    /// Finds an entry by full UUID or a unique prefix of at least four characters.
    public func entry(matching reference: String) throws -> CNSSIHistoryEntry {
        let text = reference.lowercased()
        let matches = try entries().filter { $0.id.uuidString.lowercased().hasPrefix(text) }
        guard text.count >= 4, matches.count == 1, let match = matches.first else {
            throw CNSSIError.invalidRequest(matches.count > 1 ? "History reference \(reference) is ambiguous" : "No history entry matches \(reference)")
        }
        return match
    }
}

public struct CNSSIHistoryEntry: Sendable, Identifiable {
    public var id: UUID
    public var createdAt: Date
    public var baselineID: String
    public var outputPath: String?
    /// Nil for entries written before `cnssi.json` existed; those recorded only ComplianceKit's manifest.
    public var summary: CNSSIGenerationSummary?
    public var ruleCount: Int?

    init(_ record: GenerationRecord) {
        id = record.id
        createdAt = record.createdAt
        baselineID = record.baselineID
        outputPath = record.outputPath
        summary = try? JSONDecoder().decode(CNSSIGenerationSummary.self, from: record.manifest)
        ruleCount = summary?.ruleIDs.count ?? (try? JSONDecoder().decode(GenerationManifest.self, from: record.manifest))?.ruleCount
    }
}
