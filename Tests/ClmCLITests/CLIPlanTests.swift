import Foundation
import Testing

@testable import CleanKit

/// The saved plans hold more than cleans. A plan belongs to the command that made it, and one an older `clm` saved still works.
@Suite struct CLIPlanTests {
    private func saved(_ fx: CLIFixture) throws -> Int {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: fx.plans)) as? [String: [String]]
        return try #require(file?["plans"]).count
    }

    @Test func aPlanOfAnotherCommandIsRefusedAndNotSpent() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        for kind in ["undo", "uninstall", "services.stop", "", "Clean"] {
            _ = try fx.approve()
            let other = try fx.rewritePlan { $0["kind"] = kind }
            for _ in 0..<2 {
                let r = try fx.clean(other)
                #expect(r.failedCleanly(2, "refused"), "\(kind): \(r.err)")
                #expect(r.err.contains("This plan was made by"))
                #expect(r.out.isEmpty)
            }
            #expect(try saved(fx) == 1)
        }
        #expect(fx.exists(fx.junk))
    }

    @Test func aPlanAnOlderClmSavedIsACleanPlan() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        _ = try fx.approve()
        let old = try fx.rewritePlan { plan in
            for key in ["kind", "arguments", "subjects", "notes"] { #expect(plan.removeValue(forKey: key) != nil, "\(key) is not saved") }
        }
        let r = try fx.clean(old)
        #expect(r.status == 0, "\(r.err)")
        #expect(!fx.exists(fx.junk))
    }

    @Test func theIdCoversEveryField() throws {
        let fx = try CLIFixture()
        defer { fx.remove() }
        let edits: [(inout [String: Any]) -> Void] = [
            { $0["arguments"] = ["x"] }, { $0["subjects"] = [["id": "x", "facts": [:]]] }, { $0["kind"] = "undo" }, { $0["pick"] = ["/"] },
            { $0["items"] = [] },
        ]
        for edit in edits {
            let shown = try fx.approve()
            #expect(try fx.rewritePlan(edit) != shown)
            let r = try fx.clean(shown)
            #expect(r.failedCleanly(2, "refused") && r.err.contains("No saved plan has the id"))
        }
        // A clean that does not say which plan is not a clean of everything.
        _ = try fx.approve()
        #expect(try fx.clean(fx.rewritePlan { $0["plan"] = nil }).failedCleanly(2, "refused"))
        #expect(fx.exists(fx.junk))
    }
}
