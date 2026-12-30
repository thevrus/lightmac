import Foundation

struct DemoSettings: Sendable {
    let environment: [String: String]

    /// `CLM_DEMO` as given: the fakes, in a given state. Nil: not a demo run.
    var raw: String? { environment["CLM_DEMO"] }
    /// `askEmpty` is the older spelling of `ask-empty`; both open the same step.
    var step: DemoStep? { raw.flatMap { DemoStep(rawValue: $0 == "askEmpty" ? "ask-empty" : $0) } }
    var settingsPage: String? {
        guard let raw, raw.hasPrefix("settings:") else { return nil }
        return String(raw.dropFirst("settings:".count))
    }
    /// `CLM_BREW=missing` pretends Homebrew is not here; `CLM_BREW=fails` that nothing installs.
    var brew: String? { environment["CLM_BREW"] }
    /// `CLM_UPDATES=none`: no app that updates itself.
    var noSelfUpdates: Bool { environment["CLM_UPDATES"] == "none" }
    /// `CLM_FDA=off`: Full Disk Access is off, so the top bar shows its Disk Access pill.
    var noFullDiskAccess: Bool { environment["CLM_FDA"] == "off" }

    /// `CLM_AGENTS` for Settings > Developers: `added` (all of it), `path` (added where Terminal must be told to look),
    /// `taken` (the person's own files have the places), `fails` (adding cannot write) or `none` (not in this copy).
    var agents: String? { environment["CLM_AGENTS"] }

    static let current = DemoSettings(environment: ProcessInfo.processInfo.environment)
}

enum DemoStep: String, CaseIterable, Sendable {
    case duplicates
    case duplicatesask
    case home
    case first
    case found
    /// Clean after a scan that found more than the one before: the line that says what grew.
    case grew
    case deep
    case deeponly
    case deepsecond
    case scanning
    case deepask
    case deepmoved
    /// Ready to clean on the made-up developer Mac, with its recently used row.
    case deepdetails
    /// The same page with a big Bun cache, and what is in "Used recently" open.
    case recentGroup = "recent-group"
    case details
    case review
    case kept
    /// Optional with 34 items in five kinds: the pick list grouped.
    case reviewMany = "review-many"
    /// Optional's one-by-one sheet open over the list.
    case reviewDeck = "review-deck"
    case more
    case palette
    /// The Tools page in the top bar: every tool as a tile (`tools` is Apps > Tools).
    case toolsPage = "tools-page"
    case paletteInstall = "palette-install"
    case paletteClean = "palette-clean"
    case paletteUninstall = "palette-uninstall"
    /// Clean running, frozen at 40% moved; `cleaning-check` before the first byte moves.
    case cleaning
    case cleaningCheck = "cleaning-check"
    case cleaned
    case rescanned
    case undone
    case firstrun
    /// The first run's screens; `welcome-trash` with the test file moved, `welcome-back` after Undo, `welcome-access` last.
    case welcome
    case welcomeUndo = "welcome-undo"
    case welcomeTrash = "welcome-trash"
    case welcomeBack = "welcome-back"
    case welcomeAccess = "welcome-access"
    case store
    case storepicks
    case collection
    case category
    case app
    case appinstalled
    case storesearch
    case storenothing
    case got
    case installed
    case updates
    case updatestools
    /// One app just updated: its toast, with the app's picture.
    case updated
    /// Apps > Left behind; `leftovers-moved` just after Move to Trash, with one item macOS refused.
    case leftovers
    case leftoversMoved = "leftovers-moved"
    /// Duplicates and AI Tools just after Move to Trash.
    case duplicatesMoved = "duplicates-moved"
    case aiMoved = "ai-moved"
    /// Apps > Tools with the made-up formulae; `toolsremove` opens Remove's question for ffmpeg.
    case tools, toolsremove
    /// Updates on a Mac with no Homebrew: the install guide.
    case nobrew
    case uninstall
    case stays
    case uninstalled
    case menubar
    case ignored
    case settings
    case shown
    case fresh
    case deps
    case depsChecking = "deps:checking"
    case depsOpen = "deps:open"
    case depsLeft = "deps:left"
    case depsConfirm = "deps:confirm"
    case depsResult = "deps:result"
    case history
    case activity
    case activityDetailed = "activity:detailed"
    case mymac
    case about
    case systemdata
    case systemdataClean = "systemdata:clean"
    case systemdataOpen = "systemdata:open"
    case startupServices = "startup:services"
    case ai
    case status
    case statusHover = "status-hover"
    case statusScrub = "status-scrub"
    case statusLoading = "status-loading"
    case fixes
    case optimize
    case optimized
    case optimizing
    case analyze
    case analyzed
    case biggest
    case biggestQuestion = "biggest-question"
    case biggestMoved = "biggest-moved"
    case startup
    case ask
    case askTicked = "ask-ticked"
    case askQuestion = "ask-question"
    case askMoved = "ask-moved"
    case askEmpty = "ask-empty"
    case askGoal = "ask-goal"
    case askSlow = "ask-slow"
    case askWriting = "ask-writing"
    case held

    /// A Clean scan of the made-up developer Mac rather than the plain fakes.
    var isDeep: Bool { [.deep, .deeponly, .deepsecond, .deepask, .deepmoved, .deepdetails, .recentGroup].contains(self) }
}
