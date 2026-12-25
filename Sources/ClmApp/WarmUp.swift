import CleanKit
import Foundation

extension AppModel {
    /// After the launch scan and its own reads, the quick tabs read their lists one after another, so the first click on
    /// each shows it at once. Started at utility priority (`onScanned`); reads only, nothing is ticked or moved. Stops on
    /// battery at half or less, in Low Power Mode, on a hot Mac and while a clean runs, and tries again after the next
    /// scan. The slow reads (System Data, Duplicates, Folders) stay on demand.
    func warmUp() async {
        guard backgroundWork, !warmed else { return }
        await warming.run { [self] in await warmSteps() }
    }

    private func warmSteps() async {
        let steps: [@MainActor () async -> Void] = [
            { [uninstall] in await uninstall.load() },
            { [updates] in await updates.load() },
            // A loaded Store looks again on every `load()`: not needed here.
            { [store] in if !store.loaded { await store.load() } },
            { [startup] in if startup.report == nil { await startup.load() } },
            { [brewServices] in if brewServices.state == nil { await brewServices.load() } },
            { [statusTiles, uninstall] in await statusTiles.load(known: uninstall.loaded ? uninstall.apps : nil) },
            { [aiTools] in await aiTools.load() },
        ]
        for step in steps {
            guard mayWarm() else { return }
            await step()
        }
        warmed = true
    }

    private func mayWarm() -> Bool {
        !removals.isBusy() && Power.read().allowsBackgroundWork
            && [.nominal, .warm].contains(Heat(ProcessInfo.processInfo.thermalState))
    }
}
