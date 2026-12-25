import CleanKit
import SwiftUI
import Uninstall

/// The apps of one answer, each with a tick, and the one button that asks before anything moves. The rows, the ticks and
/// the button are the ones every other answer has.
struct AskAppsList: View {
    var listing: AskApps.Listing
    var apps: AskApps
    /// Another page is moving files, or another question is open.
    var isHeld: Bool

    var body: some View {
        let batch = listing.batch
        let chosen = listing.apps.filter(batch.isTicked)
        VStack(alignment: .leading, spacing: Space.item) {
            if listing.offersAll {
                SectionHeader(title: "Apps", count: listing.apps.count, bytes: listing.apps.reduce(0) { $0 + $1.bytes }) {
                    if !listing.tickable.isEmpty {
                        SelectAllButton(allSelected: listing.allTicked, action: listing.tickAll).disabled(isHeld)
                    }
                }
            }
            ForEach(listing.apps) { AskAppRow(app: $0, listing: listing, isHeld: isHeld) }
        }
        .rows()
        if !listing.removed.isEmpty {
            HStack(spacing: Space.pair) {
                Text("Moved \(L10n.apps(listing.removed.count)) to the Trash (\(listing.movedBytes.bytesText)).").monospacedDigit()
                if apps.canUndo(listing) {
                    Button("Undo") { Task { await apps.undo(listing) } }.disabled(isHeld)
                } else if listing.undoable.isEmpty {
                    Text("The Trash was emptied.").foregroundStyle(Look.muted)
                }
            }
            .settles()
        }
        if let note = listing.note { Text(note).detail() }
        if listing.apps.contains(where: { !listing.isGone($0) }) {
            HStack(spacing: Space.pair) {
                if batch.working { Waiting("Moving to the Trash") }
                Spacer(minLength: Space.item)
                if !batch.working, !batch.heldBack.isEmpty {
                    Button("Include their data…") { apps.includeData(listing) }
                        .help("Settings and documents these apps saved. Not selected unless you add them.")
                        .inlineLink()
                        .disabled(isHeld)
                }
                RemoveButton(title: title(chosen), busy: batch.working || listing.asking) { await apps.press(listing) }
                    .disabled(isHeld || chosen.isEmpty)
                    .help("Shows every file that goes, then asks before anything moves.")
            }
        }
    }

    private func title(_ chosen: [InstalledApp]) -> String {
        let verb = listing.batch.quitFirst(chosen) ? "Quit and Uninstall" : "Uninstall"
        switch chosen.count {
        case 0: return "Uninstall…"
        case 1: return "\(verb) \(chosen[0].name)…"
        default: return "\(verb) \(L10n.apps(chosen.count))…"
        }
    }
}

private struct AskAppRow: View {
    var app: InstalledApp
    var listing: AskApps.Listing
    var isHeld: Bool

    var body: some View {
        let gone = listing.isGone(app)
        HStack(spacing: Space.pair) {
            Group {
                if gone {
                    Color.clear.accessibilityHidden(true)
                } else {
                    Tick(state: listing.batch.isTicked(app) ? .on : .off, label: "Select \(app.name) to uninstall") { listing.toggle(app) }
                        .disabled(isHeld || !listing.canTick(app))
                }
            }
            .frame(width: FoldColumns.tickWidth)
            HStack(spacing: Space.item) {
                AppPicture(icon: AppIcons.face(path: app.path, token: app.cask, name: app.name), size: Look.fileIcon)
                FileWords(
                    name: app.name, note: note(gone), size: listing.bytes(app) > 0 ? listing.bytes(app).bytesText : "", path: app.path)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func note(_ gone: Bool) -> String {
        if gone { return "In the Trash" }
        if let refusal = listing.refusal(app) {
            return refusal.words(for: app.name).joined(separator: " ")
        }
        var parts: [String] = []
        if let used = AskApps.lastUsed(listing.batch.use(app)) { parts.append(used.prefix(1).uppercased() + used.dropFirst()) }
        if let n = listing.leftovers(app), n > 0 {
            parts.append("\(n) \(n == 1 ? "leftover goes" : "leftovers go") with it")
        }
        return parts.joined(separator: " · ")
    }
}
