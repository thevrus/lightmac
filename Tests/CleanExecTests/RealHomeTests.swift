import Foundation
import Testing

@testable import CleanExec
@testable import CleanKit

/// A test run that got the real home moves nothing, whoever calls the remover. The "real home" here is a fixture:
/// `CLM_TEST_REAL_HOME` names it, and that only adds to the account's own.
@Test(arguments: ["CLM_HOME", "CLM_ISOLATED", "CLM_NO_INDEX"])
func aTestRunWithTheRealHomeMovesNothing(_ name: String) throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    let before = f.listing(), item = f.home + "/Library/Caches/a"
    let ownHome = [name: "1"], realHome = [name: "1", "CLM_TEST_REAL_HOME": f.home]
    let r = f.remover()
    let plan = r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: [])
    #expect(plan.items.count == 1)

    r.env = realHome
    #expect { try r.executeNow(plan) } throws: { "\($0)".contains("real one") }
    // Not even a journal folder is made there.
    #expect(f.listing() == before && !f.fm.fileExists(atPath: f.trash) && !f.fm.fileExists(atPath: r.journal.dir))

    // With a home of the test's own the same plan moves, and only the real home stops its undo.
    r.env = ownHome
    let record = try r.executeNow(plan)
    #expect(record.moved.map(\.original) == [item])
    r.env = realHome
    #expect { try r.undoNow(record.id) } throws: { "\($0)".contains("real one") }
    #expect(!f.fm.fileExists(atPath: item))
    r.env = ownHome
    #expect(try r.undoNow(record.id).restored == [item])
    #expect(f.listing() == before)
}

/// The app and a plain `clm` set no test variable: the real home is theirs to clean.
@Test func withoutATestVariableTheRealHomeIsCleaned() throws {
    let f = Fixture()
    f.file("Library/Caches/a/x")
    let r = f.remover()
    r.env = ["CLM_TEST_REAL_HOME": f.home]
    let record = try r.executeNow(r.plan([f.item("Library/Caches/a")], maxTier: .junk, picked: []))
    #expect(record.moved.count == 1)
    #expect(try r.undoNow(record.id).failed.isEmpty)
}
