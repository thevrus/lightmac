@testable import ClmApp
import AppKit
import Testing

@MainActor private func sorts() -> DropdownList {
    DropdownList(rows: ["By Name", "By Size", "By Last Opened"].map { .init(name: $0) }, chosen: 1)
}

@MainActor @Test func theCardOpensWithTheChosenRowLit() {
    let list = sorts()
    #expect(list.lit == 1)
    #expect(list.press(.pick) == .pick(1))
    #expect(DropdownList(rows: [.init(name: "A")], chosen: 7).lit == nil, "a chosen value not in the list lights nothing")
}

@MainActor @Test func arrowsMoveTheLitRowAndStopAtTheEnds() {
    let list = sorts()
    #expect(list.press(.down) == .stay)
    #expect(list.lit == 2)
    _ = list.press(.down)
    #expect(list.lit == 2, "no wrapping past the last row, as in a macOS menu")
    _ = list.press(.home)
    #expect(list.lit == 0)
    _ = list.press(.up)
    #expect(list.lit == 0)
    _ = list.press(.end)
    #expect(list.press(.pick) == .pick(2))
}

@MainActor @Test func escCloses_andReturnWithNothingLitCloses() {
    #expect(sorts().press(.close) == .close)
    let none = DropdownList(rows: [.init(name: "A"), .init(name: "B")], chosen: nil)
    #expect(none.lit == nil)
    #expect(none.press(.pick) == .close)
    _ = none.press(.up)
    #expect(none.lit == 1, "up from nothing lights the last row")
}

@MainActor @Test func typingANameLightsIt() {
    let list = sorts()
    let now = Date()
    _ = list.press(.type("n"), at: now)
    #expect(list.lit == 0, "a word in the name counts: n finds By Name")
    _ = list.press(.type("b"), at: now.addingTimeInterval(5))
    _ = list.press(.type("y"), at: now.addingTimeInterval(5.1))
    #expect(list.press(.space, at: now.addingTimeInterval(5.2)) == .stay, "a space between letters is part of the name")
    _ = list.press(.type("l"), at: now.addingTimeInterval(5.3))
    #expect(list.lit == 2, "by l finds By Last Opened")
    #expect(list.press(.space, at: now.addingTimeInterval(9)) == .pick(2), "a space on its own picks")
}

@MainActor @Test func keysMapAsInAMacOSPopUp() {
    func key(_ code: UInt16, _ text: String? = nil, _ mods: NSEvent.ModifierFlags = []) -> DropdownList.Key? {
        DropdownList.key(code: code, characters: text, modifiers: mods)
    }
    #expect(key(125) == .down)
    #expect(key(126) == .up)
    #expect(key(36) == .pick)
    #expect(key(76) == .pick)
    #expect(key(49, " ") == .space)
    #expect(key(53) == .close)
    #expect(key(2, "d") == .type("d"))
    #expect(key(13, "w", .command) == nil, "Command shortcuts are left to the app")
    #expect(key(48, "\t") == nil)
}

@MainActor @Test func theChosenRowOpensOverTheControl() {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    let window = NSRect(x: 100, y: 100, width: 800, height: 600)
    let control = NSRect(x: 300, y: 400, width: 100, height: 24)
    let card = CGSize(width: 150, height: 3 * 28 + 2 * Space.line)
    let frame = DropdownPopover.frame(card: card, rows: 3, chosen: 1, control: control, window: window, screen: screen)
    // Row 1's middle, counted from the card's top, is on the control's middle.
    #expect(abs((frame.maxY - (Space.line + 28 * 1.5)) - control.midY) < 0.01)
    #expect(frame.minX == control.minX - Space.line, "the words line up with the control’s words")

    let atEdge = NSRect(x: 820, y: 400, width: 70, height: 24)
    let right = DropdownPopover.frame(card: card, rows: 3, chosen: 0, control: atEdge, window: window, screen: screen)
    #expect(right.maxX == atEdge.maxX + Space.line, "a card that would leave the window lines up with the control’s right edge")

    let high = NSRect(x: 300, y: 890, width: 100, height: 24)
    let kept = DropdownPopover.frame(card: card, rows: 3, chosen: 2, control: high, window: window, screen: screen)
    #expect(kept.maxY <= screen.maxY, "the card stays on the screen")
    #expect(DropdownPopover.frame(card: card, rows: 3, chosen: 0, control: control, window: window, screen: screen).width >= 150)
}
