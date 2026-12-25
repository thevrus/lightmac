import AppKit
import CleanKit
import Foundation
import Observation

// The staged-decision deck and its key mapping are adapted from Tidy (MIT, Sources/Tidy/Cleanup/CleanupSession.swift
// `decide`/`undoDecision` and Deck.swift `KeyCatcher`). Nothing here moves a file: Apply hands the Trash list to the list
// the deck came from, which moves it the way it always does.

/// Keep or Trash: what the user said about one card. Nothing moves until Apply.
enum DeckDecision: Equatable, Sendable { case keep, trash }

struct DeckCard: Identifiable, Equatable, Sendable {
    var id: String { path }
    var path: String
    var name: String
    var bytes: UInt64
    var why: String
    var changed: Date?
    /// The list it came from already selects it: it starts as Trash. Everything else starts as Keep.
    var startsTrash = false

    var place: String { Paths.tilde((path as NSString).deletingLastPathComponent) }
}

extension DeckCard {
    init(item: Item, startsTrash: Bool = false) {
        // Every card needs a decision; saying so again tells nothing. The rule's own reasons say why it was found.
        let reasons = item.reasons.filter { !$0.isEmpty && $0 != "needs your decision" }
        self.init(
            path: item.path, name: (item.path as NSString).lastPathComponent, bytes: item.bytes,
            why: reasons.isEmpty ? item.name : "\(item.name): \(reasons.joined(separator: ", "))",
            changed: item.measure.newest > 0 ? Date(timeIntervalSince1970: TimeInterval(item.measure.newest)) : nil,
            startsTrash: startsTrash)
    }
}

enum DeckKey: Equatable {
    case trash, keep, preview, undo

    /// ← Trash, → Keep, Space Quick Look, ⌘Z undo the last decision. Any other key, or any of these with ⌘, ⌃ or ⌥
    /// (but ⌘Z), is left to the window. A held key decides once: a repeat never stages the next cards.
    static func of(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isRepeat: Bool) -> DeckKey? {
        let held = modifiers.intersection([.command, .control, .option, .shift])
        if keyCode == 6, held == .command { return isRepeat ? nil : .undo }
        guard held.isEmpty, !isRepeat else { return nil }
        switch keyCode {
        case 123: return .trash
        case 124: return .keep
        case 49: return .preview
        default: return nil
        }
    }
}

/// One card at a time. Decisions are staged with an undo stack; `toTrash` is what Apply hands on.
@MainActor @Observable
final class ReviewDeck: Identifiable {
    let cards: [DeckCard]
    private(set) var index = 0
    private(set) var decisions: [String: DeckDecision]
    private var undoStack: [(index: Int, id: String, previous: DeckDecision)] = []

    init(_ cards: [DeckCard]) {
        // One card per path: a list can name a path twice, and a decision is about the file.
        var seen = Set<String>()
        self.cards = cards.filter { seen.insert($0.path).inserted }
        decisions = Dictionary(uniqueKeysWithValues: self.cards.map { ($0.path, $0.startsTrash ? .trash : .keep) })
    }

    var current: CardState? { index < cards.count ? CardState(card: cards[index], decision: decision(cards[index])) : nil }
    var isDone: Bool { index >= cards.count }
    var canUndo: Bool { !undoStack.isEmpty }
    /// "3 of 12".
    var position: String { cards.isEmpty ? "" : "\(min(index + 1, cards.count)) of \(cards.count)" }

    func decision(_ card: DeckCard) -> DeckDecision { decisions[card.path] ?? .keep }

    func decide(_ d: DeckDecision) {
        guard index < cards.count else { return }
        let card = cards[index]
        undoStack.append((index, card.path, decision(card)))
        decisions[card.path] = d
        index += 1
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        decisions[last.id] = last.previous
        index = last.index
    }

    /// The key's work. Preview is the view's: it returns false so the view opens Quick Look.
    @discardableResult func handle(_ key: DeckKey) -> Bool {
        switch key {
        case .trash: decide(.trash)
        case .keep: decide(.keep)
        case .undo: undo()
        case .preview: return false
        }
        return true
    }

    /// Every card marked Trash, in deck order: the only paths Apply hands on.
    var toTrash: [DeckCard] { cards.filter { decision($0) == .trash } }
    var trashBytes: UInt64 { toTrash.reduce(0) { $0 + $1.bytes } }

    /// "3 to the Trash · 2.1 GB", or "Nothing chosen yet".
    var summary: String {
        let going = toTrash
        return going.isEmpty ? "Nothing chosen yet" : "\(going.count) to the Trash · \(trashBytes.bytesText)"
    }

    struct CardState: Equatable {
        var card: DeckCard
        var decision: DeckDecision
    }
}
