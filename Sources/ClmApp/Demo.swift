#if DEBUG
    import AppKit
    import SwiftUI

    /// Debug builds only. Puts the app in a given state at launch, for screenshots and manual checks.
    /// `CLM_DEMO=found CLM_APPEARANCE=dark swift run ClmApp` drives the fakes, buttons included.
    /// `CLM_LOOK=fresh` runs the real engines and only looks: it opens screens, never presses Clean,
    /// Uninstall or Undo. Prints `CLM_WINDOW <number>` once the state is on screen, for `screencapture -l`.
    @MainActor
    enum Demo {
        static var env: [String: String] { DemoSettings.current.environment }
        static var active: Bool { env["CLM_DEMO"] != nil || env["CLM_LOOK"] != nil }

        /// `CLM_BEHIND=1` never takes the focus.
        static var behind: Bool { active && env["CLM_BEHIND"] != nil }

        private static var started = false

        static func run(_ app: AppModel) async {
            // `.task` can fire again; the steps run once.
            guard !started else { return }
            started = true
            switch env["CLM_APPEARANCE"] {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            default: break
            }
            if behind {
                // Someone is working on this Mac: the window is captured by number, wherever it is.
                NSApp.setActivationPolicy(.accessory)
                NSApp.windows.first { $0.canBecomeMain }?.order(env["CLM_BEHIND"] == "front" ? .above : .below, relativeTo: 0)
            } else {
                // A screenshot of an inactive window shows grey controls; bring ours to the front.
                NSApp.activate(ignoringOtherApps: true)
                NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
            }
            resize()
            if let looks = env["CLM_LOOK"] {
                // Each step, in light then dark, announced as `CLM_SHOT <name> <window>` with time to capture it.
                for step in looks.split(separator: ",").map(String.init) {
                    await look(step, app)
                    for mode in ["light", "dark"] {
                        NSApp.appearance = NSAppearance(named: mode == "dark" ? .darkAqua : .aqua)
                        try? await Task.sleep(for: .seconds(1.5))
                        let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
                        let window = main?.attachedSheet ?? main
                        print("CLM_SHOT \(step.replacingOccurrences(of: ":", with: "-"))-\(mode) \(window?.windowNumber ?? 0)")
                        fflush(stdout)
                        try? await Task.sleep(for: .seconds(2.5))
                    }
                    app.clean.details = nil
                }
                print("CLM_DONE")
                fflush(stdout)
                return
            }
            // Buttons are pressed only on the fakes, never on engines that work on this Mac.
            if DemoSettings.current.raw != nil, !app.backgroundWork {
                await act(DemoSettings.current, app)
            }
            resize()
            try? await Task.sleep(for: .seconds(1.2))
            let demo = DemoSettings.current
            let window: NSWindow?
            if demo.step == .menubar {
                window = NSApp.windows.last { $0.isVisible && !$0.className.contains("StatusBar") && !$0.canBecomeMain }
            } else if demo.step == .recentGroup {
                // The popover is a window of its own.
                window = subject?.childWindows?.first ?? subject
            } else {
                window = subject
            }
            if let window { pose(window) }
            if let file = env["CLM_PNG"], let shown = window?.attachedSheet ?? window { draw(shown, to: file) }
            print("CLM_WINDOW \((window?.attachedSheet ?? window)?.windowNumber ?? 0)")
            fflush(stdout)
            if let keys = env["CLM_DROPDOWN"] { await openDropdown(keys) }
        }

        /// `CLM_PNG=<file>` draws our own window into a picture, for when `screencapture -l` is not allowed.
        /// Only this window is drawn; nothing else on the screen is read.
        private static func draw(_ window: NSWindow, to file: String) {
            guard let view = window.contentView?.superview ?? window.contentView,
                let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
        }

        /// `CLM_SCROLL=300` scrolls the page down.
        private static func pose(_ window: NSWindow) {
            func scrolls(_ view: NSView) -> [NSScrollView] { ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrolls) }
            if let down = env["CLM_SCROLL"].flatMap(Double.init), let root = window.contentView,
                let page = scrolls(root).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            {
                page.contentView.scroll(to: NSPoint(x: page.contentView.bounds.minX, y: page.contentView.bounds.minY + down))
                page.reflectScrolledClipView(page.contentView)
            }
        }

        /// `CLM_DROPDOWN=open` opens the top dropdown on screen and prints `CLM_MENU_OPEN`, for a picture of the card.
        /// `CLM_DROPDOWN=down,return` also sends those keys to the open card, one a second, then prints what is chosen.
        /// With `CLM_SNAP=folder` the window is drawn before (`closed`), while open (`open`, the card drawn on it) and after.
        private static func openDropdown(_ script: String) async {
            try? await Task.sleep(for: .seconds(0.5))
            let keys: [String: (UInt16, String)] = [
                "down": (125, "\u{F701}"), "up": (126, "\u{F700}"), "return": (36, "\r"), "escape": (53, "\u{1B}"),
                "space": (49, " "),
            ]
            let folder = env["CLM_SNAP"]
            if let folder { snap(to: folder, as: "closed") }
            DropdownAnchorNSView.openFirst()
            try? await Task.sleep(for: .seconds(0.6))
            print("CLM_MENU_OPEN")
            fflush(stdout)
            if let folder { snap(to: folder, as: "open") }
            for key in script.split(separator: ",").map(String.init) where key != "open" {
                try? await Task.sleep(for: .seconds(1))
                let (code, text) = keys[key] ?? (0, key)
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil, characters: text, charactersIgnoringModifiers: text,
                    isARepeat: false, keyCode: code)
                if let event { NSApp.postEvent(event, atStart: false) }
                print("CLM_KEY \(text.debugDescription)")
                fflush(stdout)
            }
            guard script != "open" else { return }
            try? await Task.sleep(for: .seconds(0.5))
            if let folder { snap(to: folder, as: "after") }
            print(DropdownPopover.shown == nil ? "CLM_MENU_CLOSED" : "CLM_MENU_STILL_OPEN")
            fflush(stdout)
        }

        /// Draws each of our windows to `<folder>/<state>-<n>.png`, with the windows it holds (an open card) drawn on it
        /// where they are. Only our own windows are drawn; nothing else on the screen is read.
        static func snap(to folder: String, as state: String = "open") {
            func rep(_ window: NSWindow) -> NSBitmapImageRep? {
                guard let view = window.contentView?.superview ?? window.contentView,
                    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { return nil }
                view.cacheDisplay(in: view.bounds, to: rep)
                return rep
            }
            for (n, window) in NSApp.windows.enumerated() where window.isVisible && window.parent == nil {
                guard let base = rep(window) else { continue }
                let image = NSImage(size: window.frame.size, flipped: false) { _ in
                    base.draw(in: NSRect(origin: .zero, size: window.frame.size))
                    for child in window.childWindows ?? [] where child.isVisible {
                        let at = NSPoint(x: child.frame.minX - window.frame.minX, y: child.frame.minY - window.frame.minY)
                        // Over, not copied: the card's round corners show the window under them.
                        rep(child)?.draw(
                            in: NSRect(origin: at, size: child.frame.size), from: .zero, operation: .sourceOver, fraction: 1,
                            respectFlipped: false, hints: nil)
                    }
                    return true
                }
                let file = "\(folder)/\(state)-\(n).png"
                guard let tiff = image.tiffRepresentation,
                    let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else { continue }
                try? png.write(to: URL(fileURLWithPath: file))
                print("CLM_SNAP \(file)")
            }
            fflush(stdout)
        }

        /// `CLM_SIZE=800x560` sets the window's content size for a screenshot.
        private static func resize() {
            guard let size = env["CLM_SIZE"]?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
                let window = subject
            else { return }
            window.setContentSize(NSSize(width: size[0], height: size[1]))
        }

        /// Read-only on any engines: scanning and planning change nothing on disk; no action is pressed here.
        private static func look(_ what: String, _ app: AppModel) async {
            app.checkAccess()
            let parts = what.split(separator: ":", maxSplits: 1).map(String.init)
            switch parts[0] {
            case "first":
                app.go(.clean)
                await app.clean.showPrevious()
                await app.mac.load()
            case "home":
                app.go(.clean)
                await app.clean.showPrevious()
                async let fresh: Void = app.fresh.load()
                if !app.clean.hasLiveReport { await app.clean.scan() }
                await fresh
                await app.mac.load()
            case "clean", "details", "review", "more":
                app.go(.clean)
                await app.clean.showPrevious()
                async let fresh: Void = app.fresh.load()
                if !app.clean.hasLiveReport { await app.clean.scan() }
                await fresh
                if parts[0] == "details" || parts[0] == "more" {
                    app.clean.details = .clean
                } else if parts[0] == "review" {
                    app.clean.details = .review
                }
                if parts[0] == "more" { app.clean.resultsPill = .more }
                if parts[0] == "more" || parts[0] == "palette" { app.paletteOpen = parts[0] == "palette" }
            case "leftovers":
                app.go(.leftovers)
                await app.orphans.load()
            case "uninstall":
                app.go(.uninstall)
                await app.uninstall.load()
                if parts.count > 1, let pick = app.uninstall.apps.first(where: { $0.name.localizedCaseInsensitiveContains(parts[1]) }) {
                    app.batch.show(pick, tick: true)
                    await settle(app)
                }
            case "updates":
                app.go(.updates)
                await app.updates.load()
            case "store", "category", "app", "search":
                // Homebrew's real list: `store`, `category:games`, `app:obsidian`, `search:t3`.
                app.go(.install)
                await app.store.load()
                if parts[0] == "search" {
                    app.storePath = []
                    app.store.search = parts.count > 1 ? parts[1] : ""
                } else if parts.count > 1 {
                    app.open(.store(parts[0] == "app" ? .app(parts[1]) : .category(parts[1])))
                }
            case "fresh":
                app.go(.clean, route: [.page(.fresh)])
                await app.fresh.load()
            case "history":
                app.showHistory()
                await app.history.refresh()
            case "deps":
                app.go(.developer)
                await app.deps.load()
            case "duplicates":
                // The fake list only: `CLM_DEMO=duplicates` never reads a folder. Skipped while the module is off.
                guard Tab.duplicates.module != nil else { break }
                app.go(.duplicates)
                if app.duplicates.phase == .asking { await app.duplicates.agree() } else { await app.duplicates.load() }
            case "status", "status-hover", "status-scrub":
                app.go(.activity)
                past(app)
                pastActivity(app, scrub: parts[0] == "status-scrub")
            case "optimized":
                // Real engines: only reads the old Time Machine dates. Run Maintenance is never pressed here.
                app.go(.speedUp)
                await app.optimize.readSnapshots()
            case "analyzed":
                // Reads a folder's sizes, nothing else. Never the whole home here: `analyzed:/Applications`.
                app.go(.folders)
                await app.analyze.open(parts.count > 1 ? parts[1] : "/Applications")
            case "mymac":
                app.showThisMac()
                await app.mac.load()
                // Shares need two readings; the screen's own makes the first.
                await app.battery.tick()
            case "tabs":
                await TabTiming.run(app)
            case "loads":
                await LoadTiming.run(app)
            case "warm":
                await LoadTiming.warm(app)
            default:
                break
            }
        }

        private static func act(_ demo: DemoSettings, _ app: AppModel) async {
            // A made-up disk, so pictures look the same on every Mac.
            app.clean.readDisk = { (free: 76_000_000_000, total: 994_700_000_000) }  // as Status and About This Mac
            app.checkAccess()
            await app.fresh.load()
            await app.mac.load()
            if let page = demo.settingsPage { return openSettings(SettingsPage(rawValue: page) ?? .general, app) }
            guard let step = demo.step else { return }
            switch step {
            case .duplicates:
                // Skipped while the module is off.
                guard Tab.duplicates.module != nil else { break }
                await look("duplicates", app)
            case .duplicatesMoved:
                guard Tab.duplicates.module != nil else { break }
                await look("duplicates", app)
                try? await Task.sleep(for: .seconds(1))
                await app.duplicates.remove(app.duplicates.ticked)
            case .duplicatesask:
                // The question before the first look; nothing is read. `go` refuses it while the module is off.
                app.go(.duplicates)
            case .home:
                await app.clean.scan()
            case .first:
                break
            case .found, .grew:
                app.go(.clean)
                await app.clean.showPrevious()
                await app.clean.scan()
            case .deep, .deeponly, .deepsecond:
                // The made-up developer Mac: its recently used caches are rows of Clean's one number.
                app.go(.clean)
                await app.clean.scan()
            case .scanning:
                Task { await app.clean.scan() }
                // No completion to await: the endless scan never ends. Give up after a minute rather than hang.
                for _ in 0..<1200 where app.clean.progress == nil { try? await Task.sleep(for: .milliseconds(50)) }
            case .deepask:
                await app.clean.scan()
                app.deep.ask()
            case .deepmoved:
                await app.clean.scan()
                await app.deep.move(app.deep.offers.filter { $0.hard == nil })
            case .deepdetails, .recentGroup:
                app.go(.clean)
                await app.clean.scan()
                app.clean.details = .clean
            case .details, .review, .kept, .reviewMany, .reviewDeck:
                app.go(.clean)
                await app.clean.scan()
                app.clean.details = step == .details ? .clean : step == .kept ? .kept : .review
                if step == .reviewDeck {
                    // After the page is pushed: a sheet asked for mid-push is dropped with the push.
                    try? await Task.sleep(for: .seconds(1))
                    app.clean.opensDeck = true
                }
            case .more:
                app.go(.clean)
                await app.clean.scan()
                app.clean.details = .clean
                app.clean.resultsPill = .more
            case .palette:
                app.go(.clean)
                await app.clean.scan()
                app.paletteOpen = true
            case .paletteInstall, .paletteClean:
                // The bar opened on Install an App's or Clean Up's own list.
                app.go(.clean)
                await app.clean.scan()
                await app.store.load()
                app.paletteOpening = step == .paletteInstall ? "install-app" : "clean-places"
                app.paletteOpen = true
            case .paletteUninstall:
                app.go(.clean)
                await app.uninstall.load()
                app.paletteOpening = "uninstall-app"
                app.paletteOpen = true
            case .cleaning, .cleaningCheck:
                await app.clean.scan()
                let total = app.clean.plan?.bytes ?? 22_000_000_000
                app.clean.showCleaning(step == .cleaning ? .moving(moved: total * 2 / 5, total: total) : .checking)
            case .cleaned:
                await app.clean.scan()
                await app.clean.clean()
            case .rescanned:
                await app.clean.scan()
                await app.clean.clean()
                await app.clean.scan()
            case .undone:
                await app.clean.scan()
                await app.clean.clean()
                await app.clean.undo()
            case .welcome, .welcomeUndo, .welcomeTrash, .welcomeBack, .welcomeAccess:
                app.checkAccess()
                app.welcomesNewPeople = true
                guard app.startWelcome(), let welcome = app.welcome, demo.step != .welcome else { break }
                welcome.next()
                if demo.step == .welcomeAccess { welcome.next() }
                if demo.step == .welcomeTrash || demo.step == .welcomeBack { await welcome.moveToTrash() }
                if demo.step == .welcomeBack { await welcome.putBack() }
            case .firstrun:
                await app.decideFirstRun()
            case .store:
                app.go(.install)
            case .storepicks:
                app.go(.install)
                await app.store.load()
                for token in ["ghostty", "slack", "obsidian"] { app.store.ticked.insert(token) }
            case .collection:
                app.go(.install)
                await app.store.load()
                app.open(.store(.collection("developers")))
            case .category:
                app.go(.install)
                await app.store.load()
                app.open(.store(.category("browsers")))
            case .app, .appinstalled:
                app.go(.install)
                await app.store.load()
                app.open(.store(.app(step == .app ? "obsidian" : "firefox")))
            case .storesearch, .storenothing:
                app.go(.install)
                await app.store.load()
                app.store.search = step == .storesearch ? (env["CLM_QUERY"] ?? "browser") : "zzzz"
            case .got:
                app.go(.install)
                await app.store.load()
                await app.store.get("google-chrome")
            case .installed:
                app.go(.install)
                await app.store.load()
                for token in ["ghostty", "slack", "obsidian"] { app.store.ticked.insert(token) }
                await app.store.install()
            case .updates, .updatestools, .nobrew:
                app.go(.updates)
                await app.updates.load()
                app.updates.showsTools = step == .updatestools
            case .updated:
                app.go(.updates)
                await app.updates.load()
                await app.updates.update(Array(app.updates.updates.prefix(1)))
            case .leftovers, .leftoversMoved:
                await app.orphans.load()
                app.go(.leftovers)
                guard step == .leftoversMoved else { break }
                // On screen first: the toast answers a change it sees.
                try? await Task.sleep(for: .seconds(1))
                await app.orphans.remove(app.orphans.ticked)
            case .tools, .toolsremove:
                app.go(.tools)
                await app.brewTools.load()
                if step == .toolsremove, let ffmpeg = app.brewTools.all.first(where: { $0.name == "ffmpeg" }) {
                    await app.brewTools.ask(ffmpeg)
                }
            case .uninstall:
                app.go(.uninstall)
                await app.uninstall.load()
                await tick(app, 1)
                if let first = app.uninstall.apps.first { app.batch.expand(first) }
            case .stays:
                app.go(.uninstall)
                await app.uninstall.load()
                if let last = app.uninstall.apps.last { app.batch.expand(last) }
            case .uninstalled:
                app.go(.uninstall)
                await app.uninstall.load()
                await tick(app, 1)
                await app.batch.remove(Set(app.batch.going.map(\.path)))
            case .menubar:
                past(app)
                await app.clean.scan()
                // The fakes' notifier is silent: this only shows the offer row.
                await app.keep.appsTrashed(["/Users/demo/.Trash/Slack.app"])
                await app.status.readProcesses()
                showPanel(MenuBarView().environment(app), material: .menu)
            case .ignored:
                await app.clean.scan()
                app.ignore.ignore(path: "~/Library/pnpm/store")
                app.ignore.ignore(path: "~/.ollama/models")
                openSettings(.ignored, app)
            case .settings:
                openSettings(.general, app)
            case .shown:
                await app.clean.scan()
                await app.ask.ask(AskModel.examples[1])
                if let turn = app.ask.turns.first { app.ask.showInClean(turn) }
            case .fresh:
                app.go(.clean, route: [.page(.fresh)])
                await app.fresh.load()
            case .deps, .depsChecking, .depsOpen, .depsLeft, .depsConfirm, .depsResult:
                await developer(app, step)
            case .history:
                await app.clean.scan()
                await app.clean.clean()
                app.showHistory()
                await app.history.refresh()
            case .activity, .activityDetailed:
                // The fakes: made-up apps, and a Quit that never quits anything.
                app.settings.activityMode = step == .activityDetailed ? .detailed : .basic
                app.go(.activity)
                pastActivity(app)
                // The Storage tile needs a finished Space report; the demo gives it one without reading the disk.
                app.systemData.adopt(FakeSpace.wholeDisk)
            case .mymac, .about:
                // A made-up clean first, so the card has its Cleaned by LightMac row.
                await app.clean.scan()
                await app.clean.clean()
                await app.history.refresh()
                app.showThisMac()
            case .systemdata: app.go(.systemData)
            case .systemdataOpen:
                // What is in the groups, with each line's picture.
                app.systemData.opened = [.developer, .aiModels, .caches]
                app.go(.systemData)
            case .systemdataClean:
                await app.clean.scan()
                app.go(.systemData)
                app.send(to: .clean)
            case .startupServices:
                app.go(.startup)
                await app.brewServices.load()
            case .ai, .aiMoved:
                await app.clean.scan()
                app.go(.clean, route: [.page(.ai)])
                guard step == .aiMoved else { break }
                let ai = app.aiTools
                await ai.load()
                try? await Task.sleep(for: .seconds(1))
                ai.setAge(.months6, for: .claudeCode)
                ai.tickChats(ai.offered(.claudeCode).map(\.id), true)
                await ai.remove(ai.tickedNames)
            case .statusLoading:
                app.go(.activity)
            case .status, .statusHover, .statusScrub:
                app.go(.activity)
                past(app)
                app.systemData.adopt(FakeSpace.wholeDisk)
                pastActivity(app, scrub: step == .statusScrub)
            case .toolsPage: app.go(.toolkit)
            case .optimize: app.go(.speedUp)
            case .optimized:
                app.go(.speedUp)
                await app.optimize.run()
            case .optimizing:
                // Slow enough for a screenshot to catch it halfway.
                app.go(.speedUp)
                app.optimize.pace = .seconds(4)
                Task { await app.optimize.run() }
                try? await Task.sleep(for: .seconds(9))
            case .analyze: app.go(.folders)
            case .analyzed:
                app.go(.folders)
                await app.analyze.start()
            case .biggest, .biggestQuestion, .biggestMoved:
                await app.clean.scan()
                app.go(.folders)
                app.analyze.pill = .biggest
                await app.biggest.look()
                if step != .biggest, let file = app.biggest.files.first(where: \.movable) { app.biggest.ask(file) }
                if step == .biggestMoved, let question = app.biggest.mover.question {
                    // The fakes' remover: it keeps a record and touches no file.
                    app.biggest.mover.question = nil
                    question.run()
                }
            case .startup: app.go(.startup)
            case .fixes:
                app.go(.speedUp)
                app.open(.fixes)
            case .ask:
                app.spot = Spot(place: .ask)
                await app.clean.scan()
                await app.ask.ask(AskModel.examples[0])
            case .askGoal:
                // "I need N GB" on the fake scan: a plan of the fewest safe items, then what waits for a decision.
                app.spot = Spot(place: .ask)
                await app.clean.scan()
                await app.ask.ask("I need 5 GB")
            case .askSlow:
                app.spot = Spot(place: .ask)
                // `CLM_ASK` asks something else, for a picture of that answer ("Give me a full checkup").
                await app.ask.ask(env["CLM_ASK"] ?? "How can I speed up my Mac?")
                // `CLM_YES` answers the question an uninstall opened. The fakes' remover touches no file.
                if env["CLM_YES"] != nil, let question = app.ask.apps.question {
                    app.ask.apps.question = nil
                    question.run()
                }
            case .askTicked, .askQuestion, .askMoved:
                app.spot = Spot(place: .ask)
                await app.clean.scan()
                await app.ask.ask(AskModel.examples[0])
                let turn = app.ask.turns[0], removal = app.ask.removal
                let picked = turn.items.filter { $0.verdict == .decide } + turn.items.prefix(1)
                picked.forEach { removal.tick($0, in: turn) }
                if step != .askTicked { await removal.ask(removal.chosen(in: turn), in: turn) }
                if step == .askMoved {
                    // The fakes' remover: it keeps a record and touches no file.
                    let question = removal.question
                    removal.question = nil
                    question?.run()
                }
            case .askEmpty:
                app.spot = Spot(place: .ask)
                await app.clean.scan()
            case .askWriting:
                app.spot = Spot(place: .ask)
                await app.clean.scan()
                await app.ask.ask(AskModel.examples[3])
                // Slow enough for a screenshot to catch it halfway.
                app.ask.pace = .milliseconds(150)
                Task { await app.ask.ask(AskModel.examples[0]) }
            case .held:
                app.go(.uninstall)
                await app.uninstall.load()
                guard let first = app.uninstall.apps.first else { break }
                app.batch.show(first, tick: true)
                await settle(app)
                if let session = app.batch.sessions[first.id], let held = session.plan?.leftovers.first(where: { !$0.preselected }) {
                    session.set(held, ticked: true)
                }
            }
        }

        private static func past(_ app: AppModel) {
            for ago in (1..<StatusModel.kept).reversed() {
                app.status.take(FakeMetrics.sample(now: Date(timeIntervalSinceNow: Double(-ago))))
            }
        }

        /// The same minute for the Status screen's own model, plus two app readings so its table has rows:
        /// the second, as on a real Mac, is the first with network and GPU numbers.
        private static func pastActivity(_ app: AppModel, scrub: Bool = false) {
            for ago in (0..<ActivityModel.kept).reversed() {
                app.activity.take(FakeMetrics.sample(now: Date(timeIntervalSinceNow: Double(-ago))))
            }
            if scrub {
                // App readings every five seconds of the last half minute, zoom.us climbing into a call around
                // twelve seconds ago: the moment `status-scrub` points at names it.
                for (n, ago) in [30, 25, 20, 15, 10, 5].enumerated() {
                    var s = FakeActivity.sample(now: Date(timeIntervalSinceNow: Double(-ago)), n: n + 1)
                    if let i = s.apps.firstIndex(where: { $0.name == "zoom.us" }) { s.apps[i].cpu = ago >= 20 ? 6 : 380 }
                    app.activity.take(s)
                }
            }
            app.activity.take(FakeActivity.sample(now: Date(), n: 1))
            app.activity.take(FakeActivity.sample(now: Date(), n: 2))
            app.activity.takeAccessories([
                AccessoryRing(name: "AirPods Pro", percent: 80, left: 80, right: 75, casePercent: 40),
                // `CLM_LOW=1`: a nearly empty device, for a picture of its warning.
                AccessoryRing(name: "Magic Trackpad", percent: ProcessInfo.processInfo.environment["CLM_LOW"] == nil ? 64 : 8),
                AccessoryRing(name: "Magic Keyboard", percent: 88, charging: true),
            ])
        }

        private static func developer(_ app: AppModel, _ step: DemoStep) async {
            let deps = app.deps
            app.go(.developer)
            func until(_ done: () -> Bool) async {
                for _ in 0..<600 where !done() { try? await Task.sleep(for: .milliseconds(100)) }
            }
            await until { deps.phase == .loaded && deps.builds.loaded }
            if step == .depsChecking { return await until { !deps.builds.offered.isEmpty } }
            await until { deps.builds.checking == nil && !deps.builds.offered.isEmpty }
            let first = deps.developerProjects.prefix(2)
            switch step {
            case .depsOpen:
                deps.opened = Set((first + deps.developerProjects.filter { $0.name == "shop" }).map(\.root))
                first.first.map { deps.toggle($0) }
            case .depsLeft: deps.opened = Set(deps.leftOut.map { "left:" + $0.title })
            case .depsConfirm, .depsResult:
                for p in deps.developerProjects where ["engine", "sync-server", "blog"].contains(p.name) { deps.toggle(p) }
                await deps.ask()
                if step == .depsResult, let question = deps.question {
                    deps.question = nil
                    await deps.remove(Set(question.rows.map(\.path)))
                }
            default: break
            }
        }

        private static func tick(_ app: AppModel, _ n: Int) async {
            for a in app.uninstall.apps.prefix(n) { app.batch.toggle(a) }
            await settle(app)
        }

        /// The remover's answer takes a moment; give up after a minute rather than hang.
        private static func settle(_ app: AppModel) async {
            for _ in 0..<300 where !app.batch.ready { try? await Task.sleep(for: .milliseconds(200)) }
        }

        /// The window a step is about: Settings when it is open, else the main one.
        private static var subject: NSWindow? {
            let shown = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }
            return shown.first { $0.identifier?.rawValue == SettingsView.windowID } ?? shown.first
        }

        /// Opens the Settings window on a page.
        private static func openSettings(_ page: SettingsPage, _ app: AppModel) {
            app.openSettings(page)
        }

        /// The status item does not open from a synthetic click, so for screenshots the panel's view is
        /// hosted in a stand-in window on the menu material.
        private static func showPanel(_ view: some View, material: NSVisualEffectView.Material) {
            let effect = NSVisualEffectView()
            effect.material = material
            effect.state = .active
            let host = NSHostingView(rootView: view)
            host.translatesAutoresizingMaskIntoConstraints = false
            effect.addSubview(host)
            NSLayoutConstraint.activate([
                host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
                host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
                host.topAnchor.constraint(equalTo: effect.topAnchor),
                host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
            ])
            let panel = NSPanel(
                contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false)
            panel.contentView = effect
            panel.isOpaque = false
            panel.backgroundColor = .clear
            effect.wantsLayer = true
            effect.layer?.cornerRadius = Look.cardRadius
            effect.layer?.masksToBounds = true
            panel.center()
            if behind { panel.orderBack(nil) } else { panel.orderFrontRegardless() }
            panels.append(panel)
        }

        private static var panels: [NSPanel] = []
    }
#endif
