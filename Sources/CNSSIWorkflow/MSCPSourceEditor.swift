import Foundation
import CKData

/// Line-level edits to upstream mSCP YAML that keep the project's formatting
/// (two-space indentation, indented `- item` sequences) so pull requests show only real changes.
///
/// Every edit is checked by parsing the result: it must equal the original document with exactly
/// the requested change, otherwise the edit is rejected.
public nonisolated struct MSCPSourceEditor {
    public init() {}

    /// Sets a sequence of plain scalars at a mapping path, creating missing mappings.
    /// With `preservingOrder`, retained items keep their lines and new items are appended.
    /// An empty list removes the key, and any mapping left empty by that.
    /// A new top-level key is inserted before the first of `insertingBefore` present in the file, else at the end.
    public func settingList(_ items: [String], at path: [String], in source: String, preservingOrder: Bool = false,
                            insertingBefore: [String] = []) throws -> String {
        guard !path.isEmpty else { throw MSCPSourceEditError.unsupported("Empty path") }
        var lines = source.components(separatedBy: "\n")
        let original = try YAMLValue.parse(source)
        if items.isEmpty {
            guard original.value(at: path) != nil else { return source }
            try remove(path: path, lines: &lines)
            return try verified(lines, expected: original.removing(path))
        }
        var final = items
        if let block = try find(path: path, in: lines) {
            let existing = try listItems(of: block, in: lines)
            if preservingOrder {
                let wanted = Set(items)
                final = existing.map(\.value).filter(wanted.contains)
                final += items.filter { !final.contains($0) }
            }
            if existing.map(\.value) == final { return source }
            let indent = existing.first?.indent ?? block.indent + 2
            var replacement = [String]()
            if preservingOrder {
                let retained = Set(final)
                replacement = existing.filter { retained.contains($0.value) }.map { lines[$0.line] }
                let present = Set(existing.map(\.value))
                replacement += final.filter { !present.contains($0) }.map { String(repeating: " ", count: indent) + "- " + Self.scalar($0) }
            } else {
                replacement = final.map { String(repeating: " ", count: indent) + "- " + Self.scalar($0) }
            }
            lines.replaceSubrange(block.keyLine + 1 ..< block.end, with: replacement)
        } else {
            try insert(final, at: path, lines: &lines, before: insertingBefore)
        }
        return try verified(lines, expected: original.setting(.sequence(final.map(YAMLValue.string)), at: path))
    }

    /// The scalars of a sequence at a path, or nil when the key is missing.
    public func list(at path: [String], in source: String) throws -> [String]? {
        try YAMLValue.parse(source).value(at: path).map { $0.strings }
    }

    // MARK: Blocks

    struct Block { var keyLine: Int; var end: Int; var indent: Int }
    struct Item { var line: Int; var indent: Int; var value: String }

    func find(path: [String], in lines: [String]) throws -> Block? {
        var range = 0 ..< Self.contentEnd(lines)
        var indent = 0
        var found: Block?
        for (depth, key) in path.enumerated() {
            guard let block = try findKey(key, indent: indent, in: lines, range: range, nested: depth > 0) else { return nil }
            found = block
            range = block.keyLine + 1 ..< block.end
            indent = try childIndent(of: block, in: lines) ?? block.indent + 2
        }
        return found
    }

    private func findKey(_ key: String, indent: Int, in lines: [String], range: Range<Int>, nested: Bool) throws -> Block? {
        for index in range {
            let line = lines[index]
            guard Self.indentation(of: line) == indent else { continue }
            let body = line.dropFirst(indent)
            for spelling in [key, "'\(key)'", "\"\(key)\""] where body.hasPrefix(spelling + ":") {
                let rest = body.dropFirst(spelling.count + 1).trimmingCharacters(in: .whitespaces)
                guard rest.isEmpty || rest.hasPrefix("#") else {
                    throw MSCPSourceEditError.unsupported("\(key) uses an inline value; expected a block")
                }
                return Block(keyLine: index, end: blockEnd(after: index, indent: indent, in: lines, limit: range.upperBound), indent: indent)
            }
        }
        return nil
    }

    private func blockEnd(after line: Int, indent: Int, in lines: [String], limit: Int) -> Int {
        var end = line + 1
        while end < limit {
            let text = lines[end]
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                let level = Self.indentation(of: text)
                let isSiblingItem = level == indent && trimmed.hasPrefix("- ")
                if level <= indent && !isSiblingItem { break }
            }
            end += 1
        }
        while end > line + 1, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        return end
    }

    private func childIndent(of block: Block, in lines: [String]) throws -> Int? {
        for index in block.keyLine + 1 ..< block.end where !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
            return Self.indentation(of: lines[index])
        }
        return nil
    }

    private func listItems(of block: Block, in lines: [String]) throws -> [Item] {
        var items: [Item] = []
        for index in block.keyLine + 1 ..< block.end {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard trimmed.hasPrefix("- ") else {
                throw MSCPSourceEditError.unsupported("Expected a list of scalars at line \(index + 1)")
            }
            let value = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            items.append(Item(line: index, indent: Self.indentation(of: line), value: Self.unquoted(value)))
        }
        return items
    }

    private func insert(_ items: [String], at path: [String], lines: inout [String], before: [String]) throws {
        var depth = path.count - 1
        var parent: Block?
        while depth > 0 {
            if let block = try find(path: Array(path.prefix(depth)), in: lines) { parent = block; break }
            depth -= 1
        }
        let insertion: Int
        let baseIndent: Int
        if let parent {
            insertion = parent.end
            baseIndent = try childIndent(of: parent, in: lines) ?? parent.indent + 2
        } else {
            let following = try before.compactMap { try find(path: [$0], in: lines)?.keyLine }.min()
            insertion = following ?? Self.contentEnd(lines)
            baseIndent = 0
        }
        var text: [String] = []
        for (offset, key) in path.dropFirst(depth).enumerated() {
            text.append(String(repeating: " ", count: baseIndent + 2 * offset) + Self.key(key) + ":")
        }
        let itemIndent = baseIndent + 2 * (path.count - depth)
        text += items.map { String(repeating: " ", count: itemIndent) + "- " + Self.scalar($0) }
        lines.insert(contentsOf: text, at: insertion)
    }

    private func remove(path: [String], lines: inout [String]) throws {
        guard let block = try find(path: path, in: lines) else { return }
        lines.removeSubrange(block.keyLine ..< block.end)
        guard path.count > 2, let parent = try find(path: Array(path.dropLast()), in: lines),
              try childIndent(of: parent, in: lines) == nil else { return }
        try remove(path: Array(path.dropLast()), lines: &lines)
    }

    private func verified(_ lines: [String], expected: YAMLValue) throws -> String {
        let result = lines.joined(separator: "\n")
        guard try YAMLValue.parse(result) == expected else {
            throw MSCPSourceEditError.unsupported("The edit would change unrelated YAML values")
        }
        return result
    }

    // MARK: Text helpers

    static func indentation(of line: String) -> Int { line.prefix { $0 == " " }.count }

    static func contentEnd(_ lines: [String]) -> Int {
        var end = lines.count
        while end > 0, lines[end - 1].trimmingCharacters(in: .whitespaces).isEmpty { end -= 1 }
        return end
    }

    static func unquoted(_ value: String) -> String {
        for quote in ["'", "\""] where value.count >= 2 && value.hasPrefix(quote) && value.hasSuffix(quote) {
            return String(value.dropFirst().dropLast())
        }
        return value
    }

    static func needsQuotes(_ value: String) -> Bool {
        guard let first = value.first, let last = value.last else { return true }
        if first == " " || last == " " || "-?:,[]{}#&*!|>'\"%@`".contains(first) { return true }
        if value.contains(": ") || value.contains(" #") || value.hasSuffix(":") || value.contains("\n") { return true }
        if ["true", "false", "yes", "no", "null", "on", "off", "~"].contains(value.lowercased()) { return true }
        return Double(value) != nil || Int(value) != nil
    }

    static func scalar(_ value: String) -> String { needsQuotes(value) ? "'\(value.replacingOccurrences(of: "'", with: "''"))'" : value }
    static func key(_ value: String) -> String { needsQuotes(value) ? "'\(value)'" : value }
}

public nonisolated enum MSCPSourceEditError: Error, LocalizedError {
    case unsupported(String)
    public var errorDescription: String? {
        switch self { case .unsupported(let reason): "Cannot edit while keeping mSCP formatting: \(reason)" }
    }
}

nonisolated extension YAMLValue {
    func value(at path: [String]) -> YAMLValue? {
        path.reduce(Optional(self)) { $0?[$1] }
    }

    func setting(_ value: YAMLValue, at path: [String]) -> YAMLValue {
        guard let key = path.first else { return value }
        var map = object ?? [:]
        map[key] = (map[key] ?? .mapping([:])).setting(value, at: Array(path.dropFirst()))
        return .mapping(map)
    }

    /// Removes a key; mappings below the top level that become empty are removed too.
    func removing(_ path: [String], depth: Int = 0) -> YAMLValue {
        guard let key = path.first, var map = object else { return self }
        if path.count == 1 {
            map[key] = nil
        } else if let child = map[key] {
            let updated = child.removing(Array(path.dropFirst()), depth: depth + 1)
            map[key] = depth >= 1 && updated.object?.isEmpty == true ? nil : updated
        }
        return .mapping(map)
    }
}
