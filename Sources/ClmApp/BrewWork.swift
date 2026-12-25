/// The app's one Homebrew lock: every screen that runs `brew` registers here, and every "is Homebrew busy?"
/// question is answered from this one list. In-app only: the CLI's cross-process `BrewBusy` lock is not taken.
@MainActor
final class BrewWork {
    enum Worker: CaseIterable {
        case install, update, cleanup, remove

        var activity: String {
            switch self {
            case .install: "An Install"
            case .update: "An Update"
            case .cleanup: "Homebrew Cleanup"
            case .remove: "A Removal"
            }
        }
    }

    /// What a screen says while another worker holds Homebrew: "Waiting for Homebrew cleanup to finish."
    static func waitLine(for worker: Worker) -> String {
        let noun =
            switch worker {
            case .install: "install"
            case .update: "update"
            case .cleanup: "cleanup"
            case .remove: "removal"
            }
        return "Waiting for Homebrew \(noun) to finish."
    }

    private struct Entry {
        var running: () -> Bool
        var busy: () -> Bool
    }

    private var entries: [Worker: Entry] = [:]

    func register(_ worker: Worker, running: @escaping () -> Bool, busy: (() -> Bool)? = nil) {
        entries[worker] = Entry(running: running, busy: busy ?? running)
    }

    var isRunning: Bool { Worker.allCases.contains { entries[$0]?.running() ?? false } }

    func isBusy(except: Worker? = nil) -> Bool {
        Worker.allCases.contains { $0 != except && (entries[$0]?.busy() ?? false) }
    }

    /// Whether `worker` holds Homebrew.
    func holds(_ worker: Worker) -> Bool { entries[worker]?.busy() ?? false }

    var activity: String { (Worker.allCases.first { entries[$0]?.running() ?? false } ?? .cleanup).activity }
}
