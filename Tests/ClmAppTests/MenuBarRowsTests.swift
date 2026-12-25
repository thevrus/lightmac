// The menu bar panel's news rows: only when there is something to say. Fakes only.
import CleanKit
import Testing

@testable import ClmApp

private let allOn = Protection(fileVault: true, firewall: true, sip: true, gatekeeper: true)

@Test func menuSaysNothingWhenNothingIsKnownOrWrong() {
    #expect(MenuNews.rows(updates: nil, protection: nil).isEmpty)
    #expect(MenuNews.rows(updates: 0, protection: allOn).isEmpty)
    // Unread is not off.
    #expect(MenuNews.rows(updates: nil, protection: Protection()).isEmpty)
}

@Test func menuDoesNotWarnAboutTheFirewall() {
    var p = allOn
    p.firewall = false
    #expect(MenuNews.rows(updates: nil, protection: p).isEmpty)
}

@Test func menuCountsUpdatesAndOpensThem() {
    #expect(MenuNews.rows(updates: 1, protection: nil).map(\.title) == ["1 app update"])
    let two = MenuNews.rows(updates: 2, protection: nil)
    #expect(two.map(\.title) == ["2 app updates"])
    #expect(two.map(\.tab) == [.updates])
}

@Test func menuNamesTheOneProtectionThatIsOffOrCountsThem() {
    var p = allOn
    p.fileVault = false
    let one = MenuNews.rows(updates: nil, protection: p)
    #expect(one.map(\.title) == ["FileVault is off"])
    #expect(one.map(\.tab) == [.activity])
    p.gatekeeper = false
    p.firewall = false
    #expect(MenuNews.rows(updates: nil, protection: p).map(\.title) == ["2 protections are off"])
    var sip = allOn
    sip.sip = false
    #expect(MenuNews.rows(updates: nil, protection: sip).map(\.title) == ["System Integrity Protection is off"])
}

@MainActor @Test func menuReadsWhatTheAppHoldsAndStartsNoCheck() async {
    let app = AppModel(services: .fakes)
    #expect(MenuNews.rows(app).isEmpty)
    #expect(app.updates.report == nil && !app.updates.checking && app.mac.snapshot == nil)

    await app.updates.load()
    let expected = app.updates.pending.count + app.updates.others.count
    #expect(MenuNews.rows(app).map(\.title) == ["\(expected) app updates"])
}
