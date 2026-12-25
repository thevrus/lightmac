import CleanKit
import Foundation

// What the app's Left behind screen and `clm leftovers clean` share.
extension OrphanReport {
    /// The report with what the ignore list covers moved to each group's `kept`, with its reason: named, never offered.
    public func offered(_ ignore: IgnoreList) -> OrphanReport {
        var out = self
        for i in out.groups.indices {
            let why = out.groups[i].items.map { ($0, ignore.refusal(path: $0.path)) }
            out.groups[i].items = why.filter { $0.1 == nil }.map(\.0)
            out.groups[i].kept += why.compactMap { item, why in
                why.map { Refusal(path: item.path, reason: $0.sentence) }
            }
        }
        return out
    }

    /// The deleted app's groups, by the name or the identifier the list shows.
    public func groups(named name: String) -> [OrphanGroup] {
        groups.filter { [$0.name, $0.identifier].contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
    }

    /// What may go without a person ticking each row: what the engine preselects, and more of the list when asked for by
    /// path, by app or whole. Nothing `held` ever: only a tick by hand on the app's screen takes that. What is `unsure`
    /// goes only by its own path: its app may still be here. `stays` is what
    /// was asked for with the rest of its app and is kept, with its reason.
    public func selection(picks: [String], apps: [String], all: Bool) -> (chosen: Set<String>, stays: [Refusal]) {
        let named = all ? groups : apps.flatMap(groups(named:))
        let wide = named.flatMap(\.items)
        let asked = Set(picks + wide.filter { $0.unsure != true }.map(\.path))
        let unsure = wide.filter { $0.unsure == true && $0.held != true && !asked.contains($0.path) }
        let chosen = items.filter { $0.held != true && ($0.preselected || asked.contains($0.path)) }
        let everyPath = Set(picks + wide.map(\.path))
        let held = items.filter { $0.held == true && everyPath.contains($0.path) }
        let left =
            held.map { Refusal(path: $0.path, reason: $0.reason) }
            + unsure.map { Refusal(path: $0.path, reason: $0.reason + "; only `--pick` with its path takes it") }
        return (Set(chosen.map(\.path)), named.flatMap(\.kept) + left)
    }

    /// The items to hand to the remover, and what is refused before it is asked: a ticked item moves only
    /// when this report (a check made now) still offers it and it is in `named`: what the question listed.
    public func removalItems(ticked: Set<String>, named: Set<String>) -> (items: [Item], refused: [Refusal]) {
        let offered = groups.flatMap { g in g.items.map { ($0.path, (item: $0, name: g.name)) } }
        let now = Dictionary(offered, uniquingKeysWith: { a, _ in a })
        let whyNot = Dictionary(groups.flatMap(\.kept).map { ($0.path, $0.reason) }, uniquingKeysWith: { a, _ in a })
        var items: [Item] = []
        var refused: [Refusal] = []
        for path in named.sorted() {
            if !ticked.contains(path), now[path] != nil {
                refused.append(Refusal(path: path, reason: "no longer selected"))
            } else if let current = now[path] {
                let reason = "left behind by a deleted app: \(current.item.reason)"
                items.append(Item.picked(path: path, bytes: current.item.bytes, name: current.name, reason: reason))
            } else {
                refused.append(
                    Refusal(path: path, reason: whyNot[path] ?? "no longer offered: something changed since it was listed"))
            }
        }
        return (items, refused)
    }
}
