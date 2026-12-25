import BrewKit
import CleanKit
import Foundation
import Observation

struct BrewServiceControl: Sendable {
    var list: @Sendable () async -> BrewServicesState
    var perform: @Sendable (_ action: BrewServiceAction, _ name: String, _ known: [BrewService]) async -> BrewServiceOutcome

    /// Homebrew is looked up on each call, so one installed after launch is found.
    static func live() -> BrewServiceControl {
        BrewServiceControl(
            list: { await BrewServicesControl.live().list() },
            perform: { await BrewServicesControl.live().perform($0, $1, in: $2) })
    }

    static func from(_ control: BrewServicesControl) -> BrewServiceControl {
        BrewServiceControl(list: { await control.list() }, perform: { await control.perform($0, $1, in: $2) })
    }

    /// A believable list for the fakes and screenshots; its buttons change only this list.
    static func fake() -> BrewServiceControl {
        from(BrewServicesControl(brew: ScriptedServicesBrew(services: FakeBrewServices.list), currentUser: NSUserName()))
    }
}

enum FakeBrewServices {
    static let list = [
        BrewService(name: "postgresql@16", status: "started", running: true, startsAtLogin: true, user: NSUserName(), pid: 812),
        BrewService(name: "redis", status: "started", running: true, startsAtLogin: true, user: NSUserName(), pid: 815),
        BrewService(name: "ollama", status: "none", running: false, startsAtLogin: false),
        BrewService(name: "nginx", status: "started", running: true, startsAtLogin: true, user: "root", asAdmin: true),
    ]
}

/// Status > Homebrew services: what Homebrew keeps running in the background, with Stop, Start and Restart for
/// the user's own services behind a confirm. One action at a time, never while Homebrew installs or updates apps.
@MainActor @Observable
final class BrewServicesModel {
    struct Row: Identifiable, Equatable {
        var id: String { name }
        var name: String
        var detail: String
        var adminNote: String?
        var actions: [BrewServiceAction]
    }

    private(set) var state: BrewServicesState?
    private(set) var loading = false
    /// The service an action runs on. Only one at a time.
    private(set) var acting: String?
    /// The last action's failure or refusal, in one sentence.
    private(set) var message: String?
    /// The question on screen before an action. The view's dialog reads and clears it.
    var confirm: BrewServiceConfirm?

    @ObservationIgnored var isBrewBusy: () -> Bool = { false }

    private let control: BrewServiceControl
    init(control: BrewServiceControl) { self.control = control }

    func load() async {
        guard !loading else { return }
        loading = true
        state = await control.list()
        loading = false
    }

    // MARK: Actions

    /// Shows the confirm, or says why not. Runs nothing.
    func ask(_ action: BrewServiceAction, _ name: String) {
        if let why = refusal(action, name) {
            message = why
            return
        }
        message = nil
        confirm = BrewServiceConfirm(action, name)
    }

    /// The confirmed action. The list is read again afterwards, whatever brew said.
    func run(_ confirmed: BrewServiceConfirm) async {
        confirm = nil
        if let why = refusal(confirmed.action, confirmed.name) {
            message = why
            return
        }
        acting = confirmed.name
        defer { acting = nil }
        // The list on screen may be old: read it again, and refuse a service that is gone or now runs as admin.
        let now = await control.list()
        state = now
        guard case .loaded(let fresh) = now else {
            message = "Homebrew’s list of services could not be read again, so nothing was changed."
            return
        }
        if case .failure(let r) = BrewServicesControl.arguments(confirmed.action, confirmed.name, in: fresh) {
            message = r.message
            return
        }
        let outcome = await control.perform(confirmed.action, confirmed.name, fresh)
        switch outcome {
        case .done: message = nil
        case .refused(let why), .failed(let why): message = why
        }
        state = await control.list()
    }

    private func refusal(_ action: BrewServiceAction, _ name: String) -> String? {
        if let acting { return "Wait until LightMac is done with \(acting)." }
        if isBrewBusy() { return "Wait until Homebrew finishes installing or updating apps." }
        if case .failure(let r) = BrewServicesControl.arguments(action, name, in: state?.services ?? []) { return r.message }
        return nil
    }

    // MARK: Words

    /// The row at the end of Startup. Shown whenever Homebrew is there, services or not; nil only before the read or
    /// without Homebrew.
    var linkTitle: String? { state?.line }

    var failure: String? {
        if case .failed(let why)? = state { return why }
        return nil
    }

    var emptyLine: String? { state == .loaded([]) ? "Homebrew has no services on this Mac." : nil }

    let intro =
        "Databases and servers Homebrew keeps running in the background. Stopping one also stops it from starting at login. Services started as admin are only listed."

    var rows: [Row] {
        (state?.services ?? []).map { s in
            Row(name: s.name, detail: s.detail, adminNote: s.asAdmin ? BrewService.adminNote : nil, actions: Self.actions(s))
        }
    }

    /// Running: Stop and Restart. Set to start at login but not running: Start and Stop. Otherwise Start. Admin: none.
    nonisolated static func actions(_ s: BrewService) -> [BrewServiceAction] {
        if s.asAdmin { return [] }
        if s.running { return [.stop, .restart] }
        return s.startsAtLogin ? [.start, .stop] : [.start]
    }
}
