import Foundation
import Testing

@testable import CleanKit

@Suite struct LiveCommandEnvironmentTests {
    @Test func brewRunsWithoutAnalyticsOrAutoUpdate() {
        for exe in ["brew", "/opt/homebrew/bin/brew"] {
            let env = LiveCommand.environment(for: [exe, "cleanup", "-n", "--prune=all"], base: ["HOME": "/x"])
            #expect(env["HOMEBREW_NO_ANALYTICS"] == "1")
            #expect(env["HOMEBREW_NO_AUTO_UPDATE"] == "1")
            #expect(env["HOME"] == "/x")
        }
    }

    @Test func userChoicesWinExceptAnalytics() {
        let base = ["HOMEBREW_NO_AUTO_UPDATE": "", "HOMEBREW_NO_ANALYTICS": "0"]
        let env = LiveCommand.environment(for: ["brew", "cleanup", "-n"], base: base)
        #expect(env["HOMEBREW_NO_ANALYTICS"] == "1")
        #expect(env["HOMEBREW_NO_AUTO_UPDATE"] == "")
    }

    @Test func otherToolsGetNoHomebrewSettings() {
        let env = LiveCommand.environment(for: ["git", "status"], base: [:])
        let hooked = LiveCommand.environment(for: ["git", "status"], base: ["GIT_DIR": "/x/.git", "GIT_WORK_TREE": "/x", "HOME": "/h"])
        #expect(hooked["GIT_DIR"] == nil && hooked["GIT_WORK_TREE"] == nil && hooked["HOME"] == "/h")
        #expect(env["HOMEBREW_NO_ANALYTICS"] == nil)
        #expect(env["GIT_OPTIONAL_LOCKS"] == "0")
        #expect(env["GIT_NO_LAZY_FETCH"] == "1" && env["GIT_ALLOW_PROTOCOL"] == "none")
        let brew = LiveCommand.environment(for: ["brew", "update"], base: [:])
        #expect(brew["GIT_NO_LAZY_FETCH"] == nil && brew["GIT_ALLOW_PROTOCOL"] == nil, "brew's git may fetch")
    }
}
