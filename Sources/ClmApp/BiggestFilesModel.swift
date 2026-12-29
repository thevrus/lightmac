import CleanKit
import Foundation
import Observation

/// The two lists of the Folders page.
enum FoldersPill: CaseIterable, Hashable {
    case folders, biggest

    var title: String {
        switch self {
        case .folders: L10n.t("Folders")
        case .biggest: L10n.t("Biggest files")
        }
    }
}

/// Biggest files: the person's own big files from the whole home folder in one list, biggest first. Nothing is read
/// before the button, nothing is selected, and one file goes at a time, after a question.
@MainActor @Observable
final class BiggestFilesModel {
    enum Phase: Equatable { case idle, looking, loaded }

    /// More rows than anyone reads; the count over the list still covers them all.
    static let shown = 200

    private(set) var phase = Phase.idle
    private var report: BiggestFilesReport?
    /// What this page moved to the Trash since the look.
    private var gone: Set<String> = []
    private var stopFlag = StopFlag()
    private let services: Services
    /// Asks, moves and undoes with every check Folders has. A second one, so what it moved and says stays on this page.
    let mover: AnalyzeModel

    init(services: Services, removals: Removals) {
        self.services = services
        mover = AnalyzeModel(services: services, removals: removals)
        mover.onMove = { [weak self] in self?.gone.formUnion($0.moved.map(\.original)) }
        mover.onPutBack = { [weak self] in self?.gone.subtract($0) }
    }

    var files: [BigFile] { (report?.files ?? []).filter { !gone.contains($0.path) } }

    func look() async {
        guard phase != .looking, !mover.moving else { return }
        phase = .looking
        let flag = StopFlag()
        stopFlag = flag
        report = await services.biggestFiles { flag.stopped }
        gone = []
        phase = .loaded
    }

    func stop() { stopFlag.stop() }

    func ask(_ file: BigFile) {
        guard file.movable else { return }
        mover.ask(FolderEntry(path: file.path, name: file.name, isFolder: false, bytes: file.bytes))
    }

    // MARK: Words

    /// "42 files, 130 GB"
    var headline: String {
        let files = files
        if files.isEmpty { return L10n.t("No big files found") }
        return L10n.t("%1$@, %2$@", L10n.files(files.count), files.reduce(UInt64(0)) { $0 + $1.bytes }.bytesText)
    }

    /// The folder it is in, as "~/Downloads"; the home folder itself is "~".
    static func place(_ file: BigFile) -> String {
        let folder = (file.path as NSString).deletingLastPathComponent
        return folder == Paths.home ? "~" : Paths.tilde(folder)
    }

    static var scope: String {
        // One literal: the catalog key is the whole text.
        L10n.t(
            """
            Files over 250 MB, and files over 50 MB you have not opened in 6 months. \
            Apps, photo libraries, app data and code projects are left out.
            """)
    }

    var limits: [String] {
        var out: [String] = []
        if report?.stopped == true { out.append(L10n.t("Stopped early, so this is only part of the list.")) }
        if (report?.unreadable ?? 0) > 0 { out.append(L10n.t("Some folders could not be read, so files in them are missing here.")) }
        let hidden = files.count - Self.shown
        if hidden > 0 { out.append(L10n.t("%@ more, all smaller than these.", L10n.files(hidden))) }
        return out
    }

    /// When it was last of use, as far as macOS knows. Never a guess: without an opening date it says when it changed.
    static func note(_ file: BigFile, now: Date = Date()) -> String {
        func ago(_ date: Date) -> String {
            let words = RelativeDateTimeFormatter()
            words.locale = L10n.locale
            words.dateTimeStyle = .named
            return words.localizedString(for: min(date, now), relativeTo: now)
        }
        let use =
            switch file.opened {
            case .at(let date): L10n.t("Last opened %@", ago(date))
            case .never: L10n.t("Never opened")
            case .unknown: L10n.t("Last changed %@", ago(file.modified))
            }
        guard file.shared else { return use }
        return use + "\n" + L10n.t("Shares its space with a copy, so removing it may free nothing.")
    }
}
