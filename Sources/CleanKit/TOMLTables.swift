// Cuts one `[a.b]` table (with its own subtables) out of a TOML file, leaving every other line as it was, and reads
// a TOML document into plain values so the cut can be checked: the result must parse to the original minus that table.
import Foundation
import TOMLDecoder

indirect enum TOMLValue: Equatable {
    case table([String: TOMLValue])
    case array([TOMLValue])
    case string(String)
    case integer(Int64)
    case float(Double)
    case bool(Bool)
    case other(String)

    static func document(_ text: String) -> TOMLValue? {
        guard let t = try? TOMLTable(source: text) else { return nil }
        return table(t)
    }

    static func table(_ t: TOMLTable) -> TOMLValue? {
        var out: [String: TOMLValue] = [:]
        for k in t.keys {
            guard let v = value(t, k) else { return nil }
            out[k] = v
        }
        return .table(out)
    }

    private static func value(_ t: TOMLTable, _ k: String) -> TOMLValue? {
        if let v = try? t.table(forKey: k) { return table(v) }
        if let v = try? t.array(forKey: k) { return array(v) }
        if let v = try? t.string(forKey: k) { return .string(v) }
        if let v = try? t.bool(forKey: k) { return .bool(v) }
        if let v = try? t.integer(forKey: k) { return .integer(v) }
        if let v = try? t.float(forKey: k) { return .float(v) }
        if let v = try? t.offsetDateTime(forKey: k) { return .other("\(v)") }
        if let v = try? t.localDateTime(forKey: k) { return .other("\(v)") }
        if let v = try? t.localDate(forKey: k) { return .other("\(v)") }
        if let v = try? t.localTime(forKey: k) { return .other("\(v)") }
        return nil
    }

    private static func array(_ a: TOMLArray) -> TOMLValue? {
        var out: [TOMLValue] = []
        for i in 0..<a.count {
            if let v = try? a.table(atIndex: i), let t = table(v) {
                out.append(t)
            } else if let v = try? a.array(atIndex: i), let x = array(v) {
                out.append(x)
            } else if let v = try? a.string(atIndex: i) {
                out.append(.string(v))
            } else if let v = try? a.bool(atIndex: i) {
                out.append(.bool(v))
            } else if let v = try? a.integer(atIndex: i) {
                out.append(.integer(v))
            } else if let v = try? a.float(atIndex: i) {
                out.append(.float(v))
            } else if let v = try? a.offsetDateTime(atIndex: i) {
                out.append(.other("\(v)"))
            } else if let v = try? a.localDateTime(atIndex: i) {
                out.append(.other("\(v)"))
            } else if let v = try? a.localDate(atIndex: i) {
                out.append(.other("\(v)"))
            } else if let v = try? a.localTime(atIndex: i) {
                out.append(.other("\(v)"))
            } else {
                return nil
            }
        }
        return .array(out)
    }

    subscript(key: String) -> TOMLValue? {
        if case .table(let d) = self { return d[key] }
        return nil
    }

    var string: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    /// The same value without the table at `path`. Tables left empty by it are dropped too: an empty table holds nothing,
    /// and a file that named it only through its subtables no longer names it.
    func removing(_ path: [String]) -> TOMLValue? {
        guard case .table(var d) = self, let first = path.first, let inner = d[first] else { return nil }
        if path.count == 1 {
            d[first] = nil
        } else {
            guard let changed = inner.removing(Array(path.dropFirst())) else { return nil }
            d[first] = changed.isEmptyTable ? nil : changed
        }
        return .table(d)
    }

    var isEmptyTable: Bool {
        if case .table(let d) = self { return d.isEmpty }
        return false
    }

    /// Drops empty tables at every level, for comparing two documents that differ only by an empty header.
    var withoutEmptyTables: TOMLValue {
        switch self {
        case .table(let d):
            var out: [String: TOMLValue] = [:]
            for (k, v) in d {
                let x = v.withoutEmptyTables
                if !x.isEmptyTable { out[k] = x }
            }
            return .table(out)
        case .array(let a): return .array(a.map(\.withoutEmptyTables))
        default: return self
        }
    }
}

enum TOMLTables {
    /// The key path of a `[table]` header line (`[mcp_servers."my server"]` → `["mcp_servers", "my server"]`). Nil for
    /// anything else, an array-of-tables `[[x]]` included.
    static func header(_ line: Substring) -> [String]? {
        var s = line.drop { $0 == " " || $0 == "\t" }
        guard s.hasPrefix("["), !s.hasPrefix("[[") else { return nil }
        s = s.dropFirst()
        var keys: [String] = []
        while true {
            s = s.drop { $0 == " " || $0 == "\t" }
            guard let c = s.first else { return nil }
            if c == "\"" || c == "'" {
                // Basic strings with escapes are left alone: the cut is checked by parsing anyway, but only plain names
                // are offered.
                guard let end = s.dropFirst().firstIndex(of: c) else { return nil }
                let key = s[s.index(after: s.startIndex)..<end]
                if c == "\"" && key.contains("\\") { return nil }
                keys.append(String(key))
                s = s[s.index(after: end)...]
            } else {
                let key = s.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
                guard !key.isEmpty, key.allSatisfy(\.isASCII) else { return nil }
                keys.append(String(key))
                s = s.dropFirst(key.count)
            }
            s = s.drop { $0 == " " || $0 == "\t" }
            guard let n = s.first else { return nil }
            if n == "." { s = s.dropFirst(); continue }
            guard n == "]" else { return nil }
            let rest = s.dropFirst().drop { $0 == " " || $0 == "\t" }
            return rest.isEmpty || rest.hasPrefix("#") ? keys : nil
        }
    }

    /// The lines from `[path]` up to the next header that is not one of its own subtables. Nil when the table has no
    /// header of its own, or has two. Multi-line strings are stepped over, so a `[` inside one is not taken for a header.
    static func span(of path: [String], in text: String) -> Range<String.Index>? {
        var starts: [String.Index] = []
        var ends: [String.Index] = []
        var inside = false
        var quote: Substring = ""
        var lineStart = text.startIndex
        while lineStart < text.endIndex {
            let lineEnd = text[lineStart...].firstIndex(of: "\n").map { text.index(after: $0) } ?? text.endIndex
            let line = text[lineStart..<lineEnd]
            let trimmed = line.trimmingNewline
            if !quote.isEmpty {
                if line.components(separatedBy: String(quote)).count % 2 == 0 { quote = "" }
            } else if let keys = header(trimmed) {
                let ours = keys.count >= path.count && Array(keys.prefix(path.count)) == path
                if keys == path { starts.append(lineStart) }
                if inside && !ours {
                    ends.append(lineStart)
                    inside = false
                }
                if keys == path { inside = true }
            } else if let keys = arrayHeader(trimmed) {
                // `[[a.b]]` is never the table cut; one that is not its own subtable ends it.
                if keys == path { return nil }
                if inside && !(keys.count > path.count && Array(keys.prefix(path.count)) == path) {
                    ends.append(lineStart)
                    inside = false
                }
            } else if inside && trimmed.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("[") {
                // A header this cannot read, or an array line that starts with `[`: where the table ends is not known,
                // so it is not cut.
                return nil
            } else {
                for q in ["\"\"\"", "'''"] where line.components(separatedBy: q).count % 2 == 0 {
                    quote = Substring(q)
                    break
                }
            }
            lineStart = lineEnd
        }
        if inside { ends.append(text.endIndex) }
        guard starts.count == 1, let start = starts.first, var end = ends.first else { return nil }
        // Comment lines right above the next header belong to it.
        if end < text.endIndex {
            var lines = text[start..<end].split(separator: "\n", omittingEmptySubsequences: false).dropLast()
            while lines.count > 1, let last = lines.last {
                guard last.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("#") else { break }
                end = last.startIndex
                lines = lines.dropLast()
            }
        }
        return start..<end
    }

    /// The key path of an array-of-tables header `[[a.b]]`, read as `[a.b]`.
    static func arrayHeader(_ line: Substring) -> [String]? {
        let s = line.drop { $0 == " " || $0 == "\t" }
        guard s.hasPrefix("[["), let close = s.range(of: "]]") else { return nil }
        return header(Substring(String(s[s.index(after: s.startIndex)..<close.lowerBound]) + "]" + s[close.upperBound...]))
    }

    /// The text without the table at `path`, or nil when it cannot be cut out cleanly: the result must parse to the
    /// original minus that table, with nothing else changed.
    static func removing(_ path: [String], from text: String) -> String? {
        guard let before = TOMLValue.document(text), let expected = before.removing(path), let span = span(of: path, in: text) else {
            return nil
        }
        var out = text
        out.removeSubrange(span)
        guard let after = TOMLValue.document(out), after.withoutEmptyTables == expected.withoutEmptyTables else { return nil }
        return out
    }
}

extension Substring {
    fileprivate var trimmingNewline: Substring {
        var s = self
        while s.last == "\n" || s.last == "\r" { s = s.dropLast() }
        return s
    }
}
