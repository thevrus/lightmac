import CleanKit
import Foundation

/// The three screens a new person sees once: what LightMac does, a try of Undo on a file of our own, and Full Disk
/// Access. Nothing is scanned until the last one's button, so macOS asks for no folder before the person knows why.
@MainActor @Observable
final class WelcomeModel {
    enum Step: Int { case hello, undo, access }

    /// The test file: where it is, or what is happening to it.
    enum Trial: Equatable {
        case ready, moving
        /// The removal's id, for its Undo.
        case inTrash(String)
        case returning(String)
        case back
        case failed(String)
    }

    private(set) var step: Step
    private(set) var trial = Trial.ready
    /// A Mac that is new too goes on to Pick Your Apps, as it always did.
    let offersApps: Bool
    /// The last button was pressed: the app takes over from here.
    @ObservationIgnored var onDone: () -> Void = {}

    nonisolated static let testName = "LightMac test file.txt"
    nonisolated private static let testFolder = "/Library/Caches/LightMac"

    private let services: Services
    private let removals: Removals
    private let settings: AppSettings

    init(services: Services, removals: Removals, settings: AppSettings, offersApps: Bool) {
        self.services = services
        self.removals = removals
        self.settings = settings
        self.offersApps = offersApps
        step = Step(rawValue: settings.welcomeStep) ?? .hello
        if step == .undo, let left = Self.leftInTrash(services) { trial = .inTrash(left) }
    }

    /// LightMac was quit while the test file was in the Trash: the removal to put back, so it is not forgotten there.
    private static func leftInTrash(_ services: Services) -> String? {
        let newest = services.remover.history().filter { !$0.undone }.max { $0.date < $1.date }
        guard let newest, isTrial(newest), services.stillInTrash(newest) else { return nil }
        return newest.id
    }

    /// The removal is the try of Undo and nothing else.
    nonisolated static func isTrial(_ record: RemovalRecord) -> Bool {
        record.moved.count == 1 && record.moved[0].original.hasSuffix(testFolder + "/" + testName)
    }

    /// For someone who never used LightMac on this Mac. A saved step means macOS reopened LightMac half way (it does so
    /// after Full Disk Access is turned on), and the test file's own record is in the journal by then.
    static func isDue(_ settings: AppSettings, hasReport: Bool, hasHistory: Bool) -> Bool {
        guard !settings.welcomed else { return false }
        if settings.welcomeStep > 0 { return true }
        return !settings.firstRunDecided && !hasReport && !hasHistory
    }

    func next() {
        guard let after = Step(rawValue: step.rawValue + 1) else { return finish() }
        step = after
        settings.welcomeStep = after.rawValue
    }

    /// Leaves the Undo screen. A test file still in the Trash goes back first: nothing of ours is left there.
    func leaveTrial() async {
        if case .inTrash = trial, stuck == nil {
            await putBack()
            // It could not go back: the screen stays once and says so. The next press goes on.
            if stuck != nil { return }
        }
        guard step == .undo else { return }
        next()
    }

    func finish() {
        guard !settings.welcomed else { return }
        settings.welcomed = true
        settings.welcomeStep = 0
        onDone()
    }

    /// Moves the test file through the same door, checks and journal as every other move.
    func moveToTrash() async {
        switch trial {
        case .ready, .failed: break
        default: return
        }
        trial = .moving
        let make = services.testFile, remover = services.remover
        do {
            let path = try await Background.run { Result { try make() } }.get()
            let item = Item.handPicked(path: path, bytes: 0, name: Self.testName, reason: "the welcome's test file")
            let record: RemovalRecord = try await removals.exclusive(name: "welcome") {
                let plan = await Background.run { remover.plan([item], maxTier: .idle, picked: [path]) }
                return try await remover.execute(plan)
            }
            trial =
                record.moved.isEmpty
                ? .failed(record.refused.first?.reason ?? L10n.t("It could not be moved.")) : .inTrash(record.id)
        } catch {
            trial = .failed(error.plainText)
        }
    }

    /// The problem the last Put It Back met; the file is still in the Trash then, and the button can be pressed again.
    private(set) var stuck: String?

    func putBack() async {
        guard case .inTrash(let id) = trial else { return }
        trial = .returning(id)
        stuck = nil
        do {
            let undone = try await removals.undo(id, with: services.remover, name: "welcome")
            if let failed = undone.failed.first {
                stuck = failed.reason
                trial = .inTrash(id)
            } else {
                trial = .back
            }
        } catch {
            stuck = error.plainText
            trial = .inTrash(id)
        }
    }

    /// Our own small file, in a cache folder of its own: the guard never moves anything out of LightMac's support folder,
    /// and what is left here may be cleared like any cache. Made if it is not there; one we made
    /// before is used again. Anything else under that name is someone else's, so it stays and the try stops.
    nonisolated static func makeTestFile(home: String = Paths.home) throws -> String {
        let folder = home + testFolder, path = folder + "/" + testName
        let words = Data("LightMac made this file so you could try Undo. It is safe to delete.\n".utf8)
        if Paths.exists(path) {
            // The kind and size are the name's own, never a link's target.
            let about = try FileManager.default.attributesOfItem(atPath: path)
            guard about[.type] as? FileAttributeType == .typeRegular, (about[.size] as? NSNumber)?.intValue == words.count,
                FileManager.default.contents(atPath: path) == words
            else { throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: path]) }
            return path
        }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try words.write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        return path
    }
}
