import Testing

@testable import ClmApp

/// The one in-app Homebrew lock answers every "is Homebrew busy?" question the screens asked by hand before.
@MainActor @Test func brewWorkAnswersAsTheHandWiredChecksDid() {
    var installing = false, updating = false, waitingToQuit = false, cleaning = false
    let work = BrewWork()
    work.register(.install) { installing }
    work.register(.update, running: { updating }, busy: { updating || waitingToQuit })
    work.register(.cleanup) { cleaning }
    #expect(!work.isRunning && !work.isBusy())

    // An update waiting for an app to quit holds Homebrew but runs nothing.
    waitingToQuit = true
    #expect(!work.isRunning && work.isBusy())
    #expect(work.isBusy(except: .install) && !work.isBusy(except: .update))

    waitingToQuit = false
    installing = true
    #expect(work.isRunning && work.activity == "An Install")
    #expect(work.isBusy(except: .update) && !work.isBusy(except: .install))

    installing = false
    updating = true
    #expect(work.activity == "An Update")

    updating = false
    cleaning = true
    #expect(work.holds(.cleanup) && work.isBusy(except: .install) && work.isBusy(except: .update))
    #expect(work.activity == "Homebrew Cleanup")
}
