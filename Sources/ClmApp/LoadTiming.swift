#if DEBUG
    import Darwin
    import Foundation

    /// `CLM_LOOK=loads` runs the launch scan, then each tab's first read one after another, and prints its wall time and the
    /// CPU it used (`cores` = CPU seconds per wall second). Debug builds only; reads only, nothing is pressed.
    @MainActor
    enum LoadTiming {
        static func run(_ app: AppModel) async {
            // Tabs that do not need the scan first, alone; then the scan; then what needs its result, once the app's
            // own after-scan reads (Developer, Leftovers) have finished.
            await time("status.mac") { await app.mac.load() }
            await time("status.tiles") { await app.statusTiles.load() }
            await time("uninstall") { await app.uninstall.load() }
            await time("updates") { await app.updates.load() }
            await time("store") { await app.store.load() }
            await time("startup") { await app.startup.load() }
            await time("startup.brewServices") { await app.brewServices.load() }
            await time("leftovers") { await app.orphans.load() }
            await time("developer") { await app.deps.open() }
            await time("aiTools") { await app.aiTools.load() }
            await time("history") { await app.history.refresh() }
            await time("duplicates") { await app.duplicates.load() }
            await time("fresh") { await app.fresh.load() }
            await time("clean.scan") { await app.clean.scan() }
            await time("afterScan.idle") { try? await Task.sleep(for: .seconds(20)) }
            await time("systemData") { await app.systemData.load() }
            done()
        }

        /// `CLM_LOOK=warm`: the launch scan, the warm-up, then each quick tab's first open as the user would see it.
        static func warm(_ app: AppModel) async {
            await time("clean.scan") { await app.clean.scan() }
            await time("warmUp") { await app.warmUp() }
            await time("open.uninstall") { await app.uninstall.load() }
            await time("open.updates") { await app.updates.load() }
            await time("open.store") { await app.store.load() }
            await time("open.statusTiles") { await app.statusTiles.load() }
            await time("open.aiTools") { await app.aiTools.load() }
            done()
        }

        private static func done() {
            print("CLM_LOADS_DONE")
            fflush(stdout)
        }

        private static func time(_ name: String, _ work: () async -> Void) async {
            let cpu0 = cpuSeconds()
            let start = ContinuousClock.now
            await work()
            let wall = ContinuousClock.now - start
            let cpu = cpuSeconds() - cpu0
            let secs = Double(wall.components.seconds) + Double(wall.components.attoseconds) / 1e18
            print(
                String(
                    format: "CLM_LOAD %-22@ wall=%7.0fms cpu=%7.0fms cores=%.2f", name as NSString, secs * 1000, cpu * 1000,
                    secs > 0 ? cpu / secs : 0))
            fflush(stdout)
        }

        /// User plus system CPU time of the whole process, every thread.
        private static func cpuSeconds() -> Double {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
            return s(u.ru_utime) + s(u.ru_stime)
        }
    }
#endif
