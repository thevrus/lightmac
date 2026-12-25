import AppKit
import CleanKit
import Foundation
import Uninstall

/// The questions before an uninstall and the quit that comes first, the same on the Uninstall page and in Ask.
extension UninstallBatch {
    /// Why this app stays, unless it only has to quit first: the button does that.
    func refusal(_ app: InstalledApp) -> Refusal? {
        guard let session = sessions[app.id], let why = session.appRefusal else { return nil }
        return running.contains(app.id) && why.quitMayLift && !session.isHidden ? nil : why
    }

    /// Ticked apps that stay whatever the button does, each with its reason.
    func stuck(_ apps: [InstalledApp]) -> [(app: InstalledApp, why: Refusal)] {
        apps.filter(isTicked).compactMap { app in refusal(app).map { (app, $0) } }
    }

    /// The button has something to do: an app that can go now, or one that can once it quits.
    func canPress(_ apps: [InstalledApp]) -> Bool { canRemove || (ready && !working && quitFirst(apps)) }

    private func mustQuit(_ app: InstalledApp) -> Bool { isTicked(app) && running.contains(app.id) && refusal(app) == nil }

    /// A ticked app is open: the button quits each one first. Never one that would stay anyway.
    func quitFirst(_ apps: [InstalledApp]) -> Bool {
        apps.contains(where: mustQuit)
    }

    /// The ticked apps that did not quit when asked, in a sentence. Nil when none is open.
    func stillOpen(_ apps: [InstalledApp]) -> String? {
        let open = apps.filter(mustQuit).map(\.name)
        guard !open.isEmpty else { return nil }
        let one = open.count == 1
        return "\(open.formatted(.list(type: .and))) \(one ? "is" : "are") still open. Quit \(one ? "it" : "them") and try again."
    }

    /// Asks each ticked open app to quit, never forces it, and re-plans after each: the remover's refusal lifts once the
    /// app is gone, and the question then lists exactly what will move.
    func quitTicked(_ apps: [InstalledApp]) async {
        for installed in apps where mustQuit(installed) {
            await quit(installed)
            await sessions[installed.id]?.quitApp()
        }
    }

    static func askToQuit(_ installed: InstalledApp) async {
        guard let target = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL?.path == installed.path }) else { return }
        target.terminate()
        for _ in 0..<50 where !target.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
    }

    func confirmTitle(_ apps: [InstalledApp], isTrashed: (InstalledApp) -> Bool) -> String {
        let apps = apps.filter(isTicked)
        if apps.count == 1 {
            // Its bundle is in the Trash already: only the leftovers go.
            return isTrashed(apps[0])
                ? "Move \(apps[0].name)'s leftovers to the Trash?" : "Move \(apps[0].name) and its leftovers to the Trash?"
        }
        return "Move \(L10n.apps(apps.count)) and their leftovers to the Trash?"
    }

    /// What will move, every path of it. Nothing moves before its yes, and then only what it lists.
    func removeQuestion(_ apps: [InstalledApp], model: UninstallModel, removed: @escaping @MainActor () -> Void = {}) async
        -> ListedQuestion
    {
        let going = going
        // Only apps that go, and whose permissions would go with them. Checked off the main actor.
        let paths = Set(going.map(\.path))
        let leaving = apps.filter { isTicked($0) && (paths.contains($0.path) || model.isTrashed($0)) }
        let resetting = await model.resetsPermissions(leaving.filter { paths.contains($0.path) })
        let undo = "You can undo this."
        let with = goingWith
        let names = Dictionary(apps.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        return ListedQuestion(
            title: confirmTitle(leaving, isTrashed: model.isTrashed),
            message: resetting == 0 ? undo : undo + " " + UninstallWords.permissions(apps: resetting),
            rows: going.map { item in
                let isApp = ticked.contains(item.path)
                return .init(
                    path: item.path, note: isApp ? "" : item.reasons.first?.sentence ?? "", size: item.bytes.bytesText, bytes: item.bytes,
                    owner: with[item.path].flatMap { id in names[id].map { .init(id: id, name: $0, app: id) } })
            }, button: "Move to Trash"
        ) {
            Task {
                await self.remove(Set(going.map(\.path)))
                removed()
            }
        }
    }

    func dataQuestion() -> ListedQuestion {
        // Two apps can share one.
        var seen: Set<String> = []
        let held = heldBack.map(\.leftover).filter { seen.insert($0.path).inserted }
        return ListedQuestion(
            title: "Include Their Data?",
            message: "This adds their data to the apps you selected.",
            rows: held.map { .init(path: $0.path, note: $0.reason.sentence, size: $0.sizeUnknown ? "size unknown" : $0.bytes.bytesText) },
            button: held.count == 1 ? "Include" : "Include All \(held.count)"
        ) { self.tickHeldBack(Set(held.map(\.path))) }
    }
}
