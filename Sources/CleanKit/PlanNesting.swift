import Foundation

/// The last step of every removal plan, on the disk's names for the items (`key`), shared by the real remover and
/// the fake so both plan alike: a folder that holds a refused item stays too (moving it would take the refused item
/// along), and an item inside another planned item goes with it (one move, and the outer one counts its bytes).
public enum PlanNesting {
    /// `kept`: what passed every check, in plan order, one entry per key. `refused`: every refusal so far, by key.
    /// `tilde` writes a path for a reason. Returns what goes, in plan order, and the refusals this step adds.
    public static func apply(
        kept: [(key: String, item: Item)], refused: [(key: String, path: String)], tilde: (String) -> String
    ) -> (going: [(key: String, item: Item)], refused: [Refusal]) {
        var items = Dictionary(kept.map { ($0.key, $0.item) }, uniquingKeysWith: { a, _ in a })
        var added: [Refusal] = []
        var blocked: [String: String] = [:]
        func block(above key: String, by path: String) { for a in ancestors(key) where blocked[a] == nil { blocked[a] = path } }
        for r in refused { block(above: r.key, by: r.path) }
        let innerFirst = kept.map(\.key).sorted { $0.utf8.count > $1.utf8.count }
        for key in innerFirst {
            guard let inner = blocked[key], let item = items.removeValue(forKey: key) else { continue }
            added.append(Refusal(path: item.path, reason: "holds \(tilde(inner)), which stays"))
            block(above: key, by: item.path)
        }
        for key in innerFirst {
            guard let inner = items[key], let outer = ancestors(key).first(where: { items[$0] != nil }) else { continue }
            items[outer]?.measure.bytes += inner.bytes
            items[key] = nil
        }
        return (kept.compactMap { k in items[k.key].map { (key: k.key, item: $0) } }, added)
    }

    /// Every folder above the path, nearest first, `/` left out.
    public static func ancestors(_ path: String) -> [String] {
        var out: [String] = []
        var p = (path as NSString).deletingLastPathComponent
        while p.count > 1 {
            out.append(p)
            p = (p as NSString).deletingLastPathComponent
        }
        return out
    }
}
