import Foundation
import Testing
@testable import CNSSIWorkflow

@Suite struct CNSSIMappingTableTests {
    nonisolated static let project = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let data = project.appendingPathComponent("data/cnssi-1253_2022.12.22_csv")

    @Test func canonicalTableRoundTripsTheRecordedCSVs() throws {
        let table = try CNSSIMappingTable.loadObjectiveFiles(in: Self.data)
        #expect(table.controls.count > 500)
        let reparsed = try CNSSIMappingTable(canonicalCSV: table.canonicalCSV)
        #expect(reparsed == table)
        for code in CNSSICode.allCases {
            let original = try String(contentsOf: Self.data.appendingPathComponent(CNSSIMappingTable.objectiveFilename(for: code)), encoding: .utf8)
            let derived = try CNSSIMappingTable.loadObjectiveFiles(in: try Self.directory(with: [code: table.objectiveCSV(for: code)], fallback: table))
            #expect(Set(derived.controls(for: code)) == Set(table.controls(for: code)), "\(code)")
            #expect(!original.isEmpty)
        }
    }

    @Test func canonicalFileMustAgreeWithObjectiveFiles() throws {
        var table = try CNSSIMappingTable.loadObjectiveFiles(in: Self.data)
        let directory = try Self.directory(with: [:], fallback: table)
        table.insert("ZZ-99", code: CNSSICode(rawValue: "CH")!)
        try Data(table.canonicalCSV.utf8).write(to: directory.appendingPathComponent(CNSSIMappingTable.canonicalFilename))
        #expect(throws: CNSSIError.self) { try CNSSIMappingTable.load(directory: directory) }
    }

    @Test func rejectsMalformedCanonicalRows() {
        let header = "800-53r5,CH,CM,CL,IH,IM,IL,AH,AM,AL\n"
        #expect(throws: CNSSIError.self) { try CNSSIMappingTable(canonicalCSV: header + "AC-2,y,,,,,,,,\n") }
        #expect(throws: CNSSIError.self) { try CNSSIMappingTable(canonicalCSV: header + "AC-2,x,,,,,,,,\nAC-2,,x,,,,,,,\n") }
        #expect(throws: CNSSIError.self) { try CNSSIMappingTable(canonicalCSV: "800-53r5,CH\nAC-2,x\n") }
    }

    @Test func ordersControlsNaturally() {
        let sorted = ["AC-10", "AC-2(13)", "AC-2", "AC-2(1)", "AT-1"].sorted(by: CNSSIMappingTable.controlOrder)
        #expect(sorted == ["AC-2", "AC-2(1)", "AC-2(13)", "AC-10", "AT-1"])
    }

    @Test func derivedInputsUseFilesOnDiskWhenPresent() throws {
        let table = try CNSSIMappingTable.loadObjectiveFiles(in: Self.data)
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let onDisk = try CNSSIMappingInputs.prepare(table: table, dataDirectory: Self.data, profile: .uniform(.high), scratch: scratch)
        #expect(!onDisk.isTemporary)
        #expect(onDisk.sources.map(\.id) == ["confidentiality", "integrity", "availability"])
        let derived = try CNSSIMappingInputs.prepare(table: table, dataDirectory: scratch.appendingPathComponent("none"),
                                                     profile: .uniform(.low), scratch: scratch)
        #expect(derived.isTemporary)
        #expect(try String(contentsOf: derived.sources[0].url, encoding: .utf8) == table.objectiveCSV(for: CNSSICode(rawValue: "CL")!))
    }

    /// A temporary mapping directory holding every objective CSV, with optional replacements.
    static func directory(with replacements: [CNSSICode: String], fallback: CNSSIMappingTable) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("cnssi-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for code in CNSSICode.allCases {
            try Data((replacements[code] ?? fallback.objectiveCSV(for: code)).utf8)
                .write(to: directory.appendingPathComponent(CNSSIMappingTable.objectiveFilename(for: code)))
        }
        return directory
    }
}
