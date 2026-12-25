// A JSON reader that keeps where each value sits in the text, so one entry can be cut out and every other byte of
// the file stays as the user wrote it. Only for locating: what a value means is read by JSONSerialization.
import Foundation

/// One step into a JSON value: a key of an object or a position in an array.
public enum JSONStep: Sendable, Equatable, Hashable {
    case key(String)
    case index(Int)
}

enum JSONSpans {
    indirect enum Node {
        case object([Member], Range<Int>)
        case array([Node], Range<Int>)
        case scalar(Range<Int>)

        var span: Range<Int> {
            switch self {
            case .object(_, let r), .array(_, let r), .scalar(let r): r
            }
        }
    }

    struct Member {
        var key: String
        /// Where the key's opening quote is: a member runs from here to the end of its value.
        var start: Int
        var value: Node
        var span: Range<Int> { start..<value.span.upperBound }
    }

    /// The tree of a whole document, or nil when it is not plain JSON (comments, trailing commas, text after it).
    static func parse(_ bytes: [UInt8]) -> Node? {
        var p = Parser(b: bytes)
        p.skipSpace()
        guard let node = p.value(depth: 0) else { return nil }
        p.skipSpace()
        return p.i == bytes.count ? node : nil
    }

    /// The text with the value at `path` cut out of its object or array, with the one comma that separated it.
    /// Nil when the path does not lead to one member or element, or an object on the way has a key twice.
    static func removing(_ path: [JSONStep], from bytes: [UInt8]) -> [UInt8]? {
        guard let root = parse(bytes), let last = path.last else { return nil }
        var node = root
        for step in path.dropLast() {
            guard let next = child(node, step) else { return nil }
            node = next
        }
        let spans: [Range<Int>]
        let at: Int
        switch (node, last) {
        case (.object(let members, _), .key(let k)):
            guard members.filter({ $0.key == k }).count == 1, let i = members.firstIndex(where: { $0.key == k }) else { return nil }
            spans = members.map(\.span)
            at = i
        case (.array(let items, _), .index(let i)):
            guard i >= 0, i < items.count else { return nil }
            spans = items.map(\.span)
            at = i
        default: return nil
        }
        let cut: Range<Int>
        if spans.count == 1 {
            cut = spans[0]
        } else if at < spans.count - 1 {
            // Up to the next one: takes the comma after it and the space before the next.
            cut = spans[at].lowerBound..<spans[at + 1].lowerBound
        } else {
            // The last one: from the end of the one before, taking the comma before it.
            cut = spans[at - 1].upperBound..<spans[at].upperBound
        }
        var out = bytes
        out.removeSubrange(cut)
        return out
    }

    private static func child(_ node: Node, _ step: JSONStep) -> Node? {
        switch (node, step) {
        case (.object(let members, _), .key(let k)):
            let hits = members.filter { $0.key == k }
            return hits.count == 1 ? hits[0].value : nil
        case (.array(let items, _), .index(let i)):
            return i >= 0 && i < items.count ? items[i] : nil
        default: return nil
        }
    }

    private struct Parser {
        let b: [UInt8]
        var i = 0

        mutating func skipSpace() {
            while i < b.count, b[i] == 0x20 || b[i] == 0x0A || b[i] == 0x0D || b[i] == 0x09 { i += 1 }
        }

        mutating func value(depth: Int) -> Node? {
            guard depth < 256, i < b.count else { return nil }
            let start = i
            switch b[i] {
            case UInt8(ascii: "{"):
                i += 1
                var members: [Member] = []
                skipSpace()
                if i < b.count, b[i] == UInt8(ascii: "}") {
                    i += 1
                    return .object([], start..<i)
                }
                while true {
                    skipSpace()
                    let keyStart = i
                    guard let key = string() else { return nil }
                    skipSpace()
                    guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }
                    i += 1
                    skipSpace()
                    guard let v = value(depth: depth + 1) else { return nil }
                    members.append(Member(key: key, start: keyStart, value: v))
                    skipSpace()
                    guard i < b.count else { return nil }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    if b[i] == UInt8(ascii: "}") { i += 1; return .object(members, start..<i) }
                    return nil
                }
            case UInt8(ascii: "["):
                i += 1
                var items: [Node] = []
                skipSpace()
                if i < b.count, b[i] == UInt8(ascii: "]") {
                    i += 1
                    return .array([], start..<i)
                }
                while true {
                    skipSpace()
                    guard let v = value(depth: depth + 1) else { return nil }
                    items.append(v)
                    skipSpace()
                    guard i < b.count else { return nil }
                    if b[i] == UInt8(ascii: ",") { i += 1; continue }
                    if b[i] == UInt8(ascii: "]") { i += 1; return .array(items, start..<i) }
                    return nil
                }
            case UInt8(ascii: "\""):
                guard string() != nil else { return nil }
                return .scalar(start..<i)
            default:
                // A number, true, false or null: its exact form is checked by JSONSerialization afterwards.
                while i < b.count, !",]} \n\r\t".utf8.contains(b[i]) { i += 1 }
                return i > start ? .scalar(start..<i) : nil
            }
        }

        mutating func string() -> String? {
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { return nil }
            let start = i
            i += 1
            while i < b.count {
                switch b[i] {
                case UInt8(ascii: "\\"): i += 2
                case UInt8(ascii: "\""):
                    i += 1
                    let token = Data(b[start..<i])
                    return (try? JSONSerialization.jsonObject(with: token, options: [.fragmentsAllowed])) as? String
                case 0..<0x20: return nil
                default: i += 1
                }
            }
            return nil
        }
    }

    // MARK: The same cut on parsed values, to check the text

    /// `value` with the member or element at `path` removed, or nil when the path does not lead to one.
    static func removing(_ path: [JSONStep], from value: Any) -> Any? {
        guard let first = path.first else { return nil }
        let rest = Array(path.dropFirst())
        switch (value, first) {
        case (let d as [String: Any], .key(let k)):
            guard let inner = d[k] else { return nil }
            var copy = d
            if rest.isEmpty {
                copy[k] = nil
            } else {
                guard let changed = removing(rest, from: inner) else { return nil }
                copy[k] = changed
            }
            return copy
        case (let a as [Any], .index(let i)):
            guard i >= 0, i < a.count else { return nil }
            var copy = a
            if rest.isEmpty {
                copy.remove(at: i)
            } else {
                guard let changed = removing(rest, from: a[i]) else { return nil }
                copy[i] = changed
            }
            return copy
        default: return nil
        }
    }

    static func value(at path: [JSONStep], in value: Any) -> Any? {
        var v: Any = value
        for step in path {
            switch (v, step) {
            case (let d as [String: Any], .key(let k)):
                guard let next = d[k] else { return nil }
                v = next
            case (let a as [Any], .index(let i)):
                guard i >= 0, i < a.count else { return nil }
                v = a[i]
            default: return nil
            }
        }
        return v
    }
}
