import Testing
@testable import ClmApp

/// The sidebar's rows, pure: every page stands in a row or rides a segment, and the lit row for
/// the page on screen follows the same mapping the clicks act on.
@Test func everyTabHasARowOrTheSegment() {
    let groups = sidebarGroupsData(
        cleanDetail: nil,
        storage: [.folders, .duplicates, .systemData, .developer],
        apps: [.uninstall, .updates, .install, .tools],
        mac: [.activity, .startup, .speedUp, .toolkit])
    let rows = Set(groups.flatMap(\.items).map(\.id))
    for tab in Tab.allCases where tab != .leftovers {
        #expect(rows.contains(.tab(tab)), "\(tab) has a sidebar row")
    }
    #expect(rows.contains(.ask), "Ask AI has its row under Clean")
    #expect(!rows.contains(.tab(.leftovers)), "Left Behind rides Uninstall's segment, never a row")
}

@Test func theLitRowFollowsThePage() {
    #expect(sidebarLitRow(tab: .clean, cameFrom: nil, pushedHistory: false) == .tab(.clean))
    #expect(
        sidebarLitRow(tab: .leftovers, cameFrom: nil, pushedHistory: false) == .tab(.uninstall),
        "Left Behind lights Uninstall's row")
    #expect(sidebarLitRow(tab: nil, cameFrom: nil, pushedHistory: false) == .ask, "Ask AI lights its own row")
    #expect(
        sidebarLitRow(tab: .clean, cameFrom: .duplicates, pushedHistory: true) == .tab(.duplicates),
        "History lights the row it was opened from")
    #expect(
        sidebarLitRow(tab: .clean, cameFrom: nil, pushedHistory: true) == .tab(.toolkit),
        "History with no sender rests on Tools")
}

/// A row click acts every time, even when its tab is already underneath: from Ask, from History,
/// and from a page pushed on the very tab being chosen.
@MainActor @Test func clickingARowFromAskHistoryAndAPushedPageLands() {
    let app = layoutApp(.fakes)

    app.spot = Spot(place: .ask)
    app.store.search = "fire"
    sidebarChoose(.tab(.clean), app)
    #expect(app.tab == .clean && app.spot.route.isEmpty, "from Ask, Clean lands")
    #expect(app.store.search.isEmpty, "the store search clears, as choose(_:) did")

    app.showHistory()
    #expect(app.spot.route.contains(.page(.history)))
    sidebarChoose(.tab(.clean), app)
    #expect(app.tab == .clean && app.spot.route.isEmpty, "from History pushed on Clean, Clean lands")

    app.spot = Spot(place: .tab(.install), route: [.store(.app("Firefox"))])
    sidebarChoose(.tab(.install), app)
    #expect(app.tab == .install && app.spot.route.isEmpty, "from a page pushed on Install, Install lands")

    sidebarChoose(.tab(.updates), app)
    #expect(app.tab == .updates, "another row still just goes there")
    sidebarChoose(.ask, app)
    #expect(app.spot.place == .ask, "the Ask AI row opens Ask")
}
