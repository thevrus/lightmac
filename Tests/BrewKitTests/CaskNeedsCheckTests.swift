import Testing

@testable import BrewKit

/// The catalog's word on what a cask installs with it, checked without a subprocess.
@Suite struct CaskNeedsCheckTests {
    private func check(
        _ needs: [String: CaskNeeds], installed: Set<String> = [], offered: Set<String>? = nil
    ) -> CaskNeedsCheck {
        CaskNeedsCheck(
            targets: needs.mapValues { CaskTarget(version: "1.0", needs: $0) }, offered: offered ?? Set(needs.keys), installed: installed)
    }

    @Test func aCaskThatNeedsNothingIsAlone() {
        let r = check(["notes": CaskNeeds()]).check("notes")
        #expect(r.order == ["notes"] && r.why == nil)
    }

    @Test func aCaskItNeedsComesFirstAndAnInstalledOneIsLeftOut() {
        let all = ["ace": CaskNeeds(casks: ["dock"]), "dock": CaskNeeds()]
        #expect(check(all).check("ace").order == ["dock", "ace"])
        #expect(check(all, installed: ["dock"]).check("ace").order == ["ace"])
        // The one asked for is planned even when it is installed, as an update needs.
        #expect(check(all, installed: ["ace", "dock"]).check("ace").order == [])
    }

    @Test func aCommandLineToolIsRefused() {
        let r = check(["cli": CaskNeeds(formulae: ["libfido2"]), "deep": CaskNeeds(casks: ["cli"])])
        #expect(r.check("cli").why?.contains("command line tool libfido2") == true)
        #expect(r.check("cli").order.isEmpty)
        let deep = r.check("deep")
        #expect(deep.why?.hasPrefix("deep needs cli. cli needs the command line tool libfido2") == true)
    }

    @Test func anUnpackerAndAnUnknownNeedAreRefused() {
        let r = check(["zipped": CaskNeeds(unpackers: ["unar"]), "java": CaskNeeds(unknown: ["java"])])
        #expect(r.check("zipped").why == CaskOnly.needsTool("zipped", "unar"))
        #expect(r.check("java").why?.contains("needs something clm does not check (java in its catalog entry)") == true)
    }

    @Test func aMissingCaskIsNotKnown() {
        let r = check(["orphan": CaskNeeds(casks: ["missing"])])
        #expect(r.check("orphan").why == "orphan needs missing. missing is not in Homebrew's catalog, so what it needs is not known.")
        #expect(r.check("nothing").why == "nothing is not in Homebrew's catalog, so what it needs is not known.")
        #expect(r.check("--force").why == "\"--force\" is not a cask name in Homebrew's catalog.")
    }

    @Test func aChainThatComesBackToItselfIsRefused() {
        let r = check(["loop": CaskNeeds(casks: ["loop"]), "a": CaskNeeds(casks: ["b"]), "b": CaskNeeds(casks: ["a"])])
        #expect(r.check("loop").why?.contains("loop needs itself, through loop → loop") == true)
        #expect(r.check("a").why?.contains("needs itself") == true)
    }

    @Test func aChainTooLongIsRefusedNotCut() {
        var needs: [String: CaskNeeds] = [:]
        for i in 0...13 { needs["c\(i)"] = CaskNeeds(casks: i < 13 ? ["c\(i + 1)"] : []) }
        let r = check(needs)
        #expect(r.check("c0").why?.contains("more than \(CaskNeedsCheck.depth) apps deep") == true)
        // Within the limit, followed to its end.
        #expect(r.check("c4").order.count == 10)
    }

    @Test func anInstalledCaskIsFollowedButItsContainerIsNotChecked() {
        let all = [
            "top": CaskNeeds(casks: ["mid"]), "mid": CaskNeeds(casks: ["leaf"]), "leaf": CaskNeeds(),
            "tooled": CaskNeeds(casks: ["holder"]), "holder": CaskNeeds(formulae: ["ffmpeg"]),
            "boxed": CaskNeeds(casks: ["old"]), "old": CaskNeeds(unknown: ["container type foo"]),
        ]
        #expect(check(all, installed: ["mid"]).check("top").order == ["leaf", "top"])
        #expect(check(all, installed: ["holder"]).check("tooled").why?.contains("command line tool ffmpeg") == true)
        #expect(check(all, installed: ["old"]).check("boxed").order == ["boxed"])
        #expect(check(all).check("boxed").why?.contains("container type foo") == true)
    }

    @Test func aCaskHomebrewNoLongerOffersIsNotKnownUnlessItIsAlreadyInstalled() {
        let all = ["ace": CaskNeeds(casks: ["dock"]), "dock": CaskNeeds()]
        #expect(check(all, offered: ["ace"]).check("ace").why?.contains("dock is not in Homebrew's catalog") == true)
        #expect(check(all, installed: ["dock"], offered: ["ace"]).check("ace").order == ["ace"])
    }

    @Test func environmentKeepsOnlyTheSettingsThatForbidMore() {
        let base = [
            "PATH": "/bin", "HOMEBREW_FORBIDDEN_CASKS": "evil", "HOMEBREW_CASK_OPTS": "--no-quarantine", "HOMEBREW_API_DOMAIN": "x",
        ]
        #expect(CaskOnly.passedEnvironment(base) == ["PATH": "/bin", "HOMEBREW_FORBIDDEN_CASKS": "evil"])
    }
}
