import ArgumentParser
import BrewKit
import CleanExec
import CleanKit
import Foundation
import Uninstall

struct AskCommand: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ask",
        abstract: ActionList.summary("ask"),
        discussion:
            "Answers about the disk come from the last scan; a question about the fresh Mac score or leftovers also reads the home folder. Questions about CPU, memory, battery, sleep or apps read those live, in a second or two, and never scan."
    )
    @Argument(help: "Your question, for example \"what can I delete?\"") var question: String
    @Flag(help: "Scan now and save the index, as `clm scan` does (also lets it say what grew).") var scan = false
    @Flag(help: "Skip the on-device AI and use the built-in answers.") var noAI = false
    @Flag(help: "Print JSON (default when piped).") var json = false

    struct Output: Encodable {
        var answer: AskAnswer
        /// "available", or why the on-device AI is not answering.
        var ai: String
        var scanned: Bool
    }

    func run() throws {
        let catalog = try loadRules()
        let saved = IndexedScanService(catalog: catalog).lastReport()
        let facts = LiveMacFacts(installedApps: { await LeftoverUninstaller().installedApps() })
        // Asking never scans on its own: a scan reads the whole home folder and saves the index.
        let source = AskEngine.scanSource(hasSaved: saved != nil, scanRequested: scan)
        // The pre-route sees the duplicates feed too (it is lazy, nothing is read here), so a duplicates question needs
        // no scan.
        let finder: @Sendable () async -> DuplicateReport? = { DuplicateFinder().find() }
        var probe = AskContext(report: saved, catalog: catalog)
        probe.duplicates = finder
        let route = AskRouter.route(question, tools: AskTools(probe))
        let question = question, seen = probe
        let needsScan = blocking { await AskEngine.needsScan(question, context: seen, for: .cli) }
        guard source != .none || !needsScan else {
            throw CLIError.failed("No scan yet. Run `clm scan` first, or `clm ask --scan` to scan now.")
        }
        var report = saved, previous: Report? = nil
        if source == .scanNow {
            if !wantsJSON(json) { FileHandle.standardError.write(Data("Scanning (this saves the index)…\n".utf8)) }
            report = Scanner(catalog: catalog).scan()
            previous = saved
        }
        let fresh: (@Sendable () async -> FreshSummary?)? =
            AskEngine.wantsFresh(question) ? { @Sendable in await freshSummary(catalog) } : nil
        var context = AskContext(report: report, previous: previous, catalog: catalog, fresh: fresh, facts: facts)
        let items = (report?.items ?? []).map { (path: $0.path, bytes: $0.bytes) }
        context.space = { @Sendable in await SystemDataBreakdown().run(scanItems: items) }
        context.startup = { @Sendable in StartupFinder.live.find() }
        // Read only when the question asks about duplicates, as `clm duplicates` reads them.
        context.duplicates = finder
        context.brewServices = { @Sendable in
            guard let control = try? Brew.services() else { return .noHomebrew }
            return await control.list()
        }
        // Accessory batteries, AirPods included: read only when the question asks about a named device's battery.
        context.accessories = { @Sendable in AccessoryBatteries.readAll() }
        // This Mac's identity, what is outdated (it asks Homebrew), and the removal journal: likewise only on ask.
        context.identity = { @Sendable in SystemMacHealth.identity() }
        context.updates = { @Sendable in (try? await Brew.updates(try? Brew.find()).check())?.updatesSummary }
        context.history = { @Sendable in TrashRemover(scope: .clean).history() }
        // The Activity screen's readers: `clm ask` and the app name the same apps with the same numbers.
        context.activity = .live()
        let asker = AskEngine.asker(context, useModel: !noAI)
        // The answer is printed whole, once it is written: it may be piped, and a line that holds a number must never
        // be cut. While live readings are taken (about two seconds), a terminal is told what is being read.
        if !wantsJSON(json), isatty(STDERR_FILENO) != 0 {
            switch route {
            case .activity: FileHandle.standardError.write(Data("Reading what each app uses…\n".utf8))
            case .accessories: FileHandle.standardError.write(Data("Reading accessory batteries…\n".utf8))
            case .identity: FileHandle.standardError.write(Data("Reading about this Mac…\n".utf8))
            case .updates: FileHandle.standardError.write(Data("Checking for updates…\n".utf8))
            case .history: FileHandle.standardError.write(Data("Reading your history…\n".utf8))
            case .facts: FileHandle.standardError.write(Data("Reading what your Mac is doing…\n".utf8))
            default: break
            }
        }
        let answer = blocking { await asker.ask(question) }
        let ai: String
        switch asker.availability {
        case .available: ai = "available"
        case .unavailable(let why): ai = why
        }
        if wantsJSON(json) { return try printJSON(Output(answer: answer, ai: ai, scanned: scan)) }
        print(answer.text)
        for (verdict, title) in [
            (AskVerdict.safe, "Safe to clean"), (.decide, "Needs your decision"), (.inUse, "In use, stays for now"),
            (.keep, "Your data, never cleaned"),
        ] {
            let items = answer.items.filter { $0.verdict == verdict }
            guard !items.isEmpty else { continue }
            print("\n\(title)")
            for i in items {
                print("  \(human(i.bytes).padding(toLength: 10, withPad: " ", startingAt: 0)) \(Paths.tilde(i.path))  · \(i.tier.rawValue)")
            }
        }
        if let facts = answer.facts { print("\nFacts used\n" + facts.split(separator: "\n").map { "  " + $0 }.joined(separator: "\n")) }
        if answer.next == .uninstall { print("\nTo remove an app: clm uninstall <app>, or Apps > Installed in the app.") }
        if answer.next == .duplicates { print("\nThe full list: clm duplicates, or Clean > Duplicate files in the app.") }
        if answer.next == .startup { print("\nThe full list: clm startup, or Apps > Startup in the app.") }
        if answer.next == .activity { print("\nLive, for every app: Activity in the app.") }
        print("")
        if let note = answer.note { print(note) }
        if scan { print("Scanned now and saved the scan index.") }
        let by = answer.source == .model ? "The on-device AI picked the items; the app wrote the answer" : "Answered by built-in rules"
        print("\(by). Nothing on your disk was changed.")
    }
}

/// The fresh Mac score and its biggest sure findings, as `clm fresh` computes them. Read-only.
private func freshSummary(_ catalog: Catalog) async -> FreshSummary? {
    guard let url = Baseline.locate(binary: binary), let baseline = try? Baseline.load(url) else { return nil }
    var config = FreshConfig(baseline: baseline, catalog: catalog)
    config.simulatorRuntimes = false  // reading them runs a command, and asking never does
    let finder = OwnerMapFinder(config: config, uninstaller: LeftoverUninstaller())
    let findings = await finder.findings()
    let sure = findings.filter { $0.owner == .none && $0.kind != .aiModel && $0.confidence != .possible }
    return FreshSummary(score: finder.score(findings), top: Array(sure.sorted { $0.bytes > $1.bytes }.prefix(5)))
}
