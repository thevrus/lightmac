// Ask understood as “do this”: lock the keyboard to wipe it, and caffeinate the Mac. The model is
// never asked; the answer's button is what starts ScreenWipe or KeepAwake, through `onOpen`.
import Foundation
import Testing

@testable import CleanKit
@testable import ClmApp

private final class AskerCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return n }
    func record() { lock.lock(); n += 1; lock.unlock() }
}

@MainActor private func actionApp(_ calls: AskerCalls) -> AppModel {
    struct CountingAsker: Asker {
        var calls: AskerCalls
        var availability: AskAvailability { .unavailable("test") }
        func ask(_ question: String) async -> AskAnswer {
            calls.record()
            return AskAnswer(text: "The model answered.", items: [], source: .model)
        }
    }
    if KeepAwake.shared.isOn { KeepAwake.shared.toggle() }
    return layoutApp(.fakes(asker: { _ in CountingAsker(calls: calls) }))
}

@MainActor private func askIt(_ text: String, in app: AppModel) async -> AskModel.Turn? {
    app.ask.draft = text
    await app.ask.askDraft()
    return app.ask.turns.last
}

@Test func lockAndCleanKeyboardWordsMeanTheWipe() {
    for question in [
        "lock my keyboard", "Lock my keyboard!", "lock the keyboard", "clean my keyboard",
        "I want to clean the keyboard", "please clean my screen", "wipe my display", "clean my trackpad",
    ] {
        #expect(AskAction.intent(question) == .wipeScreen, "\(question)")
    }
}

@Test func caffeinateWordsMeanKeepAwake() {
    for question in [
        "caffeinate the mac", "caffeinate my Mac", "keep my Mac awake", "keep the screen on",
        "don't let my Mac sleep", "do not let my mac sleep", "prevent my Mac from sleeping",
    ] {
        #expect(AskAction.intent(question) == .keepAwake, "\(question)")
    }
}

@Test func otherQuestionsMeanNeitherAction() {
    for question in [
        "What can I delete safely?", "Clean my Mac", "lock my Mac", "my keyboard is not working",
        "what is keeping my Mac awake?", "why won't my Mac sleep?", "How much space is left?",
    ] {
        #expect(AskAction.intent(question) == nil, "\(question)")
    }
}

@MainActor @Test func askingToLockTheKeyboardAnswersWithTheWipeToPress() async throws {
    let calls = AskerCalls()
    let app = actionApp(calls)
    let turn = try #require(await askIt("lock my keyboard", in: app))
    #expect(turn.text?.contains("Esc") == true && turn.items.isEmpty && turn.isDone)
    #expect(turn.next == .screenWipe)
    #expect(AskModel.button(.screenWipe)?.title == "Clean Screen…")
    #expect(calls.count == 0 && app.ask.draft.isEmpty)

    var opened: [AskNextStep] = []
    app.ask.onOpen = { opened.append($0) }
    app.ask.openNext(turn)
    #expect(opened == [.screenWipe])
}

@MainActor @Test func askingToCaffeinateAnswersWithKeepAwakeToPress() async throws {
    let calls = AskerCalls()
    let app = actionApp(calls)
    let turn = try #require(await askIt("caffeinate the Mac", in: app))
    #expect(turn.text?.contains("awake") == true && turn.items.isEmpty && turn.isDone)
    #expect(turn.next == .keepAwake)
    #expect(AskModel.button(.keepAwake)?.title == "Keep Screen On…")
    #expect(calls.count == 0 && app.ask.draft.isEmpty)
    #expect(!KeepAwake.shared.isOn, "asking alone switches nothing on")
}
