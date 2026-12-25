import CleanKit
import Foundation
import Observation

/// The ignore list in memory, for screenshots and tests. Stores entries the way the file store does.
final class MemoryIgnoreStore: IgnoreStore, @unchecked Sendable {
    private let lock = NSLock()
    private var held: IgnoreList

    init(_ list: IgnoreList = IgnoreList()) { held = list }

    func list() -> IgnoreList { lock.withLock { held } }

    func add(_ entry: String) throws {
        let e = IgnoreList.entry(entry)
        lock.withLock {
            if let p = e.path, !held.paths.contains(p) { held.paths.append(p) }
            if let r = e.rule, !r.isEmpty, !held.rules.contains(r) { held.rules.append(r) }
        }
    }

    func remove(_ entry: String) throws {
        let e = IgnoreList.entry(entry)
        lock.withLock {
            if let p = e.path { held.paths.removeAll { $0 == p } }
            if let r = e.rule { held.rules.removeAll { $0 == r } }
        }
    }
}

/// "Never show me this": the list as the app shows and edits it. Scans read the store themselves.
@MainActor @Observable
final class IgnoreModel {
    struct Entry: Identifiable, Equatable {
        var id: String
        var text: String
        var isRule: Bool
    }

    private(set) var entries: [Entry] = []
    /// The file is there but cannot be read: nothing can be added or removed until it is fixed.
    private(set) var damaged = false
    var failure: String?
    @ObservationIgnored var onChange: @MainActor (IgnoreList) -> Void = { _ in }

    private let store: any IgnoreStore
    init(store: any IgnoreStore) { self.store = store }

    var emptyLine: String {
        damaged
            ? "The hidden list can’t be read. Fix or remove \(Paths.tilde(IgnoreList.url().path)) to use it again."
            : "Nothing is hidden. Choose Hide on an item in Clean to hide it."
    }

    func refresh() {
        let list = store.list()
        damaged = list.damaged
        entries =
            list.paths.map { Entry(id: $0, text: Paths.tilde($0), isRule: false) }
            + list.rules.map { Entry(id: $0, text: "Everything from the rule \($0)", isRule: true) }
    }

    func ignore(path: String) { change { try store.add(Paths.expand(path)) } }

    func remove(_ entry: Entry) { change { try store.remove(entry.id) } }

    private func change(_ edit: () throws -> Void) {
        do {
            try edit()
        } catch {
            failure = (error as? IgnoreError)?.description ?? error.localizedDescription
        }
        refresh()
        onChange(store.list())
    }
}
