#if DEBUG
    import AppKit
    import SwiftUI

    /// `CLM_LOOK=tabs` switches the Apps tabs a few times and prints how long the main thread was held: the run-loop
    /// turn of the click (which draws the highlight), and the longest turn in the 800 ms after it (which builds the page). Debug builds only; reads only.
    @MainActor
    enum TabTiming {
        private static var turnStart: UInt64 = 0
        private static var longest: Double = 0
        private static var turns: [Double] = []

        static func run(_ app: AppModel) async {
            let activities = CFRunLoopActivity.afterWaiting.rawValue | CFRunLoopActivity.beforeWaiting.rawValue
            let observer = CFRunLoopObserverCreateWithHandler(nil, activities, true, CFIndex.max) { _, activity in
                let now = DispatchTime.now().uptimeNanoseconds
                if activity == .afterWaiting {
                    turnStart = now
                } else if turnStart > 0 {
                    let ms = Double(now - turnStart) / 1e6
                    turns.append(ms)
                    longest = max(longest, ms)
                }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
            let order = Area.apps.tabs
            // Round 1 is each page's first visit, its list read and built; later rounds come back to a kept page.
            app.go(.clean)
            try? await Task.sleep(for: .seconds(2))
            for round in 1...4 {
                for tab in order {
                    turns = []
                    longest = 0
                    let start = ContinuousClock.now
                    app.pick(tab)
                    try? await Task.sleep(for: .milliseconds(800))
                    let first = turns.first ?? 0
                    let wall = ContinuousClock.now - start
                    let line = String(
                        format: "CLM_TAB round=%d tab=%@ clickTurn=%.1fms pageTurn=%.1fms turns=%d on=%@", round, tab.rawValue,
                        first, longest, turns.count, app.tab?.rawValue ?? "-")
                    print(line, wall)
                    if round == 4, let folder = Demo.env["CLM_SNAP"] { Demo.snap(to: folder, as: tab.rawValue) }
                    fflush(stdout)
                }
            }
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
        }
    }
#endif
