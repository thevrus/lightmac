import AppKit
import Foundation

/// The macOS sounds a finish can make: the soft ones, by the names macOS gives their files.
enum FinishSound: String, CaseIterable, Sendable {
    case glass = "Glass"
    case blow = "Blow"
    case bottle = "Bottle"
    case hero = "Hero"
    case ping = "Ping"
    case purr = "Purr"
    case submarine = "Submarine"

    static let key = "finishSound"

    static func chosen(_ defaults: UserDefaults = .standard) -> FinishSound {
        defaults.string(forKey: key).flatMap(FinishSound.init) ?? .glass
    }

    /// Their recordings peak from -14 dB (Glass) to -5 dB (Hero). These bring each to Glass's quiet level.
    var volume: Float {
        switch self {
        case .glass: 0.45
        case .blow: 0.28
        case .bottle: 0.33
        case .hero: 0.17
        case .ping: 0.3
        case .purr: 0.31
        case .submarine: 0.25
        }
    }
}

/// What just finished, and earns a sound. A closed list on purpose: only the headline actions a person
/// presses and then waits for. Scans, ticks, background work and the smaller screens' removals stay
/// silent, so the sound keeps its meaning and never becomes noise.
enum SuccessCue: Sendable, Equatable, CaseIterable {
    case cleaned, undone, installed, updated, uninstalled

    /// The macOS system sound for the cue, played quiet (see `volume`).
    /// A finish makes the one the person chose; Pop is a short tick for putting things back.
    func soundName(_ finish: FinishSound) -> String {
        switch self {
        case .undone: "Pop"
        case .cleaned, .installed, .updated, .uninstalled: finish.rawValue
        }
    }

    /// How loud. Both system sounds peak well below full scale already; this takes them down further,
    /// so a finish is heard across the room, not flinched at.
    func volume(_ finish: FinishSound) -> Float {
        switch self {
        case .undone: 0.55
        case .cleaned, .installed, .updated, .uninstalled: finish.volume
        }
    }
}

/// The app's one door to a completion sound: the switch plus the player, read on every cue, like
/// `Analytics`. On until the person turns it off in Settings > Notifications > Sounds.
struct SuccessSounds: Sendable {
    static let enabledKey = "successSounds"

    /// Two finishes back to back (a batch, a clean right after Deep Clean) make one sound, not two.
    static let throttle: TimeInterval = 3

    private let box: Box?

    init(box: Box?) {
        self.box = box
    }

    /// The fakes' sounds: nothing plays, whatever a screenshot run or a test presses.
    static let silent = SuccessSounds(box: nil)

    /// On unless the person turned it off: the key is absent until they first touch the switch.
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: enabledKey) != nil else { return true }
        return defaults.bool(forKey: enabledKey)
    }

    /// The real player: macOS's own sounds at the cue's volume, on the main actor.
    static func live() -> SuccessSounds {
        SuccessSounds(
            box: Box(enabled: { isOn() }) { cue in
                let finish = FinishSound.chosen()
                guard let sound = NSSound(named: cue.soundName(finish)) else { return }
                // Going through the list, each sound cuts off the one before.
                playing?.stop()
                playing = sound
                sound.volume = cue.volume(finish)
                sound.play()
            })
    }

    @MainActor private static var playing: NSSound?

    @MainActor func play(_ cue: SuccessCue) {
        box?.play(cue)
    }

    /// The finish sound now, for the person who asked to hear it: every press sounds, however quick.
    @MainActor func preview() {
        box?.preview()
    }

    /// The throttle's memory, shared by every copy of the struct. Locked: `play` is called from the
    /// main actor, but the box must still be safe to hold in the `Sendable` services.
    final class Box: @unchecked Sendable {
        private let enabled: @Sendable () -> Bool
        private let now: @Sendable () -> Date
        @MainActor private let player: @MainActor (SuccessCue) -> Void
        private let lock = NSLock()
        private var last: Date?

        init(
            enabled: @escaping @Sendable () -> Bool, now: @escaping @Sendable () -> Date = { Date() },
            player: @escaping @MainActor (SuccessCue) -> Void
        ) {
            self.enabled = enabled
            self.now = now
            self.player = player
        }

        @MainActor func preview() { player(.cleaned) }

        @MainActor func play(_ cue: SuccessCue) {
            guard enabled() else { return }
            let at = now()
            lock.lock()
            let quiet = last.map { at.timeIntervalSince($0) < SuccessSounds.throttle } ?? false
            if !quiet { last = at }
            lock.unlock()
            guard !quiet else { return }
            player(cue)
        }
    }
}
