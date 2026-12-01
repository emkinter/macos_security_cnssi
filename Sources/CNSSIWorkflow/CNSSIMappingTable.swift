import Foundation
import CKData
import ComplianceKitCore

/// The CNSSI-1253 control table: which NIST 800-53r5 controls each objective/impact code selects.
///
/// The canonical form is one CSV (`cnssi-1253_controls.csv`) with a `800-53r5` column and one
/// column per code, marked `x`. The nine per-objective CSVs used by mSCP's `generate_mapping.py`
/// are derived from it, so both representations always describe the same table.
public nonisolated struct CNSSIMappingTable: Equatable, Sendable {
    public static let canonicalFilename = "cnssi-1253_controls.csv"
    public static let controlColumn = "800-53r5"

    /// Normalized control identifier → codes that select it.
    public private(set) var controls: [String: Set<CNSSICode>]

    public init(controls: [String: Set<CNSSICode>] = [:]) {
        self.controls = controls.filter { !$0.value.isEmpty }
    }

    public func controls(for code: CNSSICode) -> [String] {
        controls.filter { $0.value.contains(code) }.map(\.key).sorted(by: Self.controlOrder)
    }

    public mutating func insert(_ control: String, code: CNSSICode) {
        let key = BaselineWorkflow.normalize(control)
        guard !key.isEmpty else { return }
        controls[key, default: []].insert(code)
    }

    // MARK: Loading

    /// Loads the canonical CSV when present (verifying any per-objective CSVs beside it), else the nine CSVs.
    public static func load(directory: URL) throws -> CNSSIMappingTable {
        let canonical = directory.appendingPathComponent(canonicalFilename)
        let objectiveFiles = CNSSICode.allCases.map { directory.appendingPathComponent(objectiveFilename(for: $0)) }
        let presentObjectiveFiles = objectiveFiles.filter { FileManager.default.fileExists(atPath: $0.path) }
        if FileManager.default.fileExists(atPath: canonical.path) {
            let table = try CNSSIMappingTable(canonicalCSV: String(contentsOf: canonical, encoding: .utf8))
            if !presentObjectiveFiles.isEmpty {
                let derived = try loadObjectiveFiles(in: directory)
                guard derived == table else {
                    throw CNSSIError.invalidData("\(canonicalFilename) and the per-objective CSVs in \(directory.lastPathComponent) disagree. Edit \(canonicalFilename), then run `cnssi data split`.")
                }
            }
            return table
        }
        guard presentObjectiveFiles.count == objectiveFiles.count else {
            let missing = objectiveFiles.filter { !presentObjectiveFiles.contains($0) }.map(\.lastPathComponent)
            throw CNSSIError.invalidData("Mapping directory \(directory.path) needs \(canonicalFilename) or all nine per-objective CSVs; missing \(missing.joined(separator: ", "))")
        }
        return try loadObjectiveFiles(in: directory)
    }

    public static func loadObjectiveFiles(in directory: URL) throws -> CNSSIMappingTable {
        var table = CNSSIMappingTable()
        for code in CNSSICode.allCases {
            let url = directory.appendingPathComponent(objectiveFilename(for: code))
            let csv = try CSVTable(text: String(contentsOf: url, encoding: .utf8))
            guard let header = csv.rows.first, header.count >= 2,
                  header[1].trimmingCharacters(in: .whitespaces) == controlColumn else {
                throw CNSSIError.invalidData("\(url.lastPathComponent) must have the columns cnssi-1253_<level>,\(controlColumn)")
            }
            for (index, row) in csv.rows.dropFirst().enumerated() where !row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                guard row.count >= 2, CNSSICode(rawValue: row[0]) == code else {
                    throw CNSSIError.invalidData("\(url.lastPathComponent) row \(index + 2) must start with \(code.rawValue)")
                }
                for control in row[1].components(separatedBy: ",") { table.insert(control, code: code) }
            }
        }
        return table
    }

    public init(canonicalCSV text: String) throws {
        let csv = try CSVTable(text: text)
        guard let header = csv.rows.first?.map({ $0.trimmingCharacters(in: .whitespaces) }),
              header.first == Self.controlColumn else {
            throw CNSSIError.invalidData("\(Self.canonicalFilename) must start with a \(Self.controlColumn) column")
        }
        var columns: [Int: CNSSICode] = [:]
        for (index, name) in header.enumerated().dropFirst() {
            guard let code = CNSSICode(rawValue: name), !columns.values.contains(code) else {
                throw CNSSIError.invalidData("Unknown or repeated column \(name) in \(Self.canonicalFilename)")
            }
            columns[index] = code
        }
        guard Set(columns.values) == Set(CNSSICode.allCases) else {
            throw CNSSIError.invalidData("\(Self.canonicalFilename) needs one column for each of \(CNSSICode.allCases.map(\.rawValue).joined(separator: ", "))")
        }
        var table = CNSSIMappingTable()
        var seen = Set<String>()
        for (index, row) in csv.rows.dropFirst().enumerated() {
            let control = BaselineWorkflow.normalize(row.first ?? "")
            guard !control.isEmpty else { continue }
            guard seen.insert(control).inserted else {
                throw CNSSIError.invalidData("\(Self.canonicalFilename) lists \(control) twice (row \(index + 2))")
            }
            for (column, code) in columns where column < row.count {
                let mark = row[column].trimmingCharacters(in: .whitespaces).lowercased()
                guard ["", "x"].contains(mark) else {
                    throw CNSSIError.invalidData("\(Self.canonicalFilename) row \(index + 2) column \(code.rawValue): use x or leave empty")
                }
                if mark == "x" { table.insert(control, code: code) }
            }
        }
        self = table
    }

    // MARK: Writing

    public var canonicalCSV: String {
        var rows = [[Self.controlColumn] + CNSSICode.allCases.map(\.rawValue)]
        for control in controls.keys.sorted(by: Self.controlOrder) {
            let codes = controls[control] ?? []
            rows.append([control] + CNSSICode.allCases.map { codes.contains($0) ? "x" : "" })
        }
        return CSVTable(rows: rows).text()
    }

    /// The `generate_mapping.py` format: `cnssi-1253_<level>,800-53r5` then `<code>,<control>` rows.
    public func objectiveCSV(for code: CNSSICode) -> String {
        let rows = [["cnssi-1253_\(code.level.rawValue)", Self.controlColumn]] + controls(for: code).map { [code.rawValue, $0] }
        return CSVTable(rows: rows).text()
    }

    public static func objectiveFilename(for code: CNSSICode) -> String {
        "cnssi-1253_\(code.objective.rawValue)_\(code.level.rawValue).csv"
    }

    public var digest: String { BaselineWorkflow.digest(Data(canonicalCSV.utf8)) }

    /// Natural order: family, base number, then enhancement (AC-2 < AC-2(1) < AC-10).
    public static func controlOrder(_ lhs: String, _ rhs: String) -> Bool {
        func key(_ control: String) -> (String, Int, Int, String) {
            let parts = control.split(separator: "-", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return (control, 0, 0, control) }
            let digits = parts[1].prefix { $0.isNumber }
            let enhancement = parts[1].drop { $0 != "(" }.dropFirst().prefix { $0.isNumber }
            return (parts[0], Int(digits) ?? 0, Int(enhancement) ?? -1, control)
        }
        let left = key(lhs), right = key(rhs)
        return (left.0, left.1, left.2, left.3) < (right.0, right.1, right.2, right.3)
    }
}

/// Mapping files handed to ComplianceKit for one profile.
public nonisolated struct CNSSIMappingInputs: Sendable {
    public var directory: URL
    public var sources: [BaselineGenerationRequest.MappingSource]
    /// Temporary directories that must outlive planning and writing.
    public var isTemporary: Bool

    /// Uses the per-objective CSVs on disk when they exist, otherwise writes them to a temporary directory.
    public static func prepare(table: CNSSIMappingTable, dataDirectory: URL, profile: ImpactProfile,
                               scratch: URL) throws -> CNSSIMappingInputs {
        let codes = profile.codes
        let onDisk = codes.map { dataDirectory.appendingPathComponent(CNSSIMappingTable.objectiveFilename(for: $0)) }
        if onDisk.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) {
            return CNSSIMappingInputs(directory: dataDirectory, sources: zip(codes, onDisk).map {
                .init(id: $0.objective.rawValue, url: $1)
            }, isTemporary: false)
        }
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        var sources: [BaselineGenerationRequest.MappingSource] = []
        for code in codes {
            let url = scratch.appendingPathComponent(CNSSIMappingTable.objectiveFilename(for: code))
            if !FileManager.default.fileExists(atPath: url.path) {
                try Data(table.objectiveCSV(for: code).utf8).write(to: url, options: .atomic)
            }
            sources.append(.init(id: code.objective.rawValue, url: url))
        }
        return CNSSIMappingInputs(directory: scratch, sources: sources, isTemporary: true)
    }
}

public nonisolated enum CNSSIError: Error, LocalizedError, Equatable {
    case invalidData(String)
    case invalidRequest(String)
    case curationRequired([[String]])

    public var errorDescription: String? {
        switch self {
        case .invalidData(let message), .invalidRequest(let message): message
        case .curationRequired(let groups):
            "Curate conflicting rule variants before writing: " + groups.map { $0.joined(separator: ", ") }.joined(separator: "; ")
        }
    }
}
