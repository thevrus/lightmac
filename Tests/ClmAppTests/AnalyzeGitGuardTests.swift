import Testing

@testable import ClmApp

/// Analyze never offers a repository's insides by size: `.git` and anything in it stay; the project may go whole.
@MainActor @Test func analyzeKeepsGitFoldersOutOfTheTrash() {
    #expect(AnalyzeModel.isInsideGit("/Users/a/code/app/.git"))
    #expect(AnalyzeModel.isInsideGit("/Users/a/code/app/.git/objects/pack"))
    #expect(!AnalyzeModel.isInsideGit("/Users/a/code/app"))
    #expect(!AnalyzeModel.isInsideGit("/Users/a/code/app.github/x"))
}
