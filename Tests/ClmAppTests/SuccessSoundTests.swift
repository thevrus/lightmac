// The completion sounds: on until turned off, quiet, and throttled so finishes never pile up.
// A recording player only; nothing is heard here.
import AppKit
import Foundation
import Synchronization
import Testing

@testable import CleanKit
@testable import ClmApp

@MainActor
private final class CueRecorder {
    var cues: [SuccessCue] = []
}

/// Sounds with a switch and a clock the test moves by hand.
@MainActor
private func sounds(
    enabled: @escaping @Sendable () -> Bool, now: @escaping @Sendable () -> Date, heard: CueRecorder
) -> SuccessSounds {
    SuccessSounds(
        box: .init(
            enabled: enabled,
            now: now,
            player: { heard.cues.append($0) }))
}

@MainActor @Test func aFinishedSoundPlaysOnlyWhileSoundsAreOn() {
    let on = Mutex(false)
    let heard = CueRecorder()
    let play = sounds(enabled: { on.withLock { $0 } }, now: { Date() }, heard: heard)
    play.play(.cleaned)
    #expect(heard.cues.isEmpty, "off is silent")
    on.withLock { $0 = true }
    play.play(.cleaned)
    #expect(heard.cues == [.cleaned])
}

@MainActor @Test func finishesBackToBackMakeOneSound() {
    let clock = Mutex(Date(timeIntervalSince1970: 0))
    let heard = CueRecorder()
    let play = sounds(enabled: { true }, now: { clock.withLock { $0 } }, heard: heard)
    play.play(.cleaned)
    play.play(.installed)
    #expect(heard.cues == [.cleaned], "a second finish inside the throttle is quiet")
    clock.withLock { $0 = $0.addingTimeInterval(SuccessSounds.throttle + 1) }
    play.play(.installed)
    #expect(heard.cues == [.cleaned, .installed])
}

@MainActor @Test func turningSoundsOffStopsTheNextCueAtOnce() {
    let on = Mutex(true)
    let clock = Mutex(Date(timeIntervalSince1970: 0))
    let heard = CueRecorder()
    let play = sounds(enabled: { on.withLock { $0 } }, now: { clock.withLock { $0 } }, heard: heard)
    play.play(.cleaned)
    clock.withLock { $0 = $0.addingTimeInterval(SuccessSounds.throttle + 1) }
    on.withLock { $0 = false }
    play.play(.undone)
    #expect(heard.cues == [.cleaned], "the switch is read on every cue")
    on.withLock { $0 = true }
    play.play(.undone)
    #expect(heard.cues == [.cleaned, .undone], "a cue while off spent none of the throttle")
}

/// On until the person turns it off: the key is absent on a fresh install.
@MainActor @Test func soundsAreOnUntilTurnedOff() throws {
    let name = testSuite("clmfm-sounds")
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(SuccessSounds.isOn(defaults))
    #expect(AppSettings(defaults: defaults).successSounds)
    AppSettings(defaults: defaults).successSounds = false
    #expect(!SuccessSounds.isOn(defaults), "the player reads the key Settings writes")
    AppSettings(defaults: defaults).successSounds = true
    #expect(SuccessSounds.isOn(defaults))
}

@Test func everyCueIsAShortQuietSystemSound() {
    for finish in FinishSound.allCases {
        for cue in SuccessCue.allCases {
            #expect(NSSound(named: cue.soundName(finish)) != nil, "\(cue.soundName(finish)) ships with macOS")
            #expect(cue.volume(finish) > 0 && cue.volume(finish) <= 0.55, "played well under full volume")
        }
        #expect(SuccessCue.undone.soundName(finish) == "Pop", "Undo keeps the short tick, whatever a finish sounds like")
        #expect(SuccessCue.cleaned.soundName(finish) == finish.rawValue)
        #expect(SuccessCue.updated.soundName(finish) == finish.rawValue)
    }
}

/// Glass until another is picked; the player reads the key Settings writes, and a name it does not know is Glass.
@MainActor @Test func thePickedSoundIsKept() throws {
    let name = testSuite("clmfm-sounds")
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    #expect(FinishSound.chosen(defaults) == .glass && AppSettings(defaults: defaults).finishSound == .glass)
    AppSettings(defaults: defaults).finishSound = .purr
    #expect(FinishSound.chosen(defaults) == .purr && AppSettings(defaults: defaults).finishSound == .purr)
    defaults.set("Sosumi", forKey: FinishSound.key)
    #expect(FinishSound.chosen(defaults) == .glass)
}

@MainActor @Test func hearingASoundInSettingsIsNeverThrottledAndHoldsBackNoFinish() {
    let heard = CueRecorder()
    let play = sounds(enabled: { true }, now: { Date(timeIntervalSince1970: 0) }, heard: heard)
    play.preview()
    play.preview()
    play.play(.installed)
    #expect(heard.cues == [.cleaned, .cleaned, .installed])
}

/// The headline path end to end: a clean that moved something chimes, its Undo chimes shorter,
/// and a scan on its own never does.
@MainActor @Test func cleanAndUndoSoundOnceEach() async {
    let clock = Mutex(Date(timeIntervalSince1970: 0))
    let heard = CueRecorder()
    let services = Services.fakes(sounds: sounds(enabled: { true }, now: { clock.withLock { $0 } }, heard: heard))
    let app = AppModel(services: services)
    await app.clean.scan()
    #expect(heard.cues.isEmpty, "finding things is not a finish")
    await app.clean.clean()
    #expect(heard.cues == [.cleaned])
    clock.withLock { $0 = $0.addingTimeInterval(SuccessSounds.throttle + 1) }
    await app.clean.undo()
    #expect(heard.cues == [.cleaned, .undone])
}
