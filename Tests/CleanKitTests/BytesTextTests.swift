import Testing

@testable import CleanKit

/// One size rule everywhere: the same count of decimals for the same range, so right-aligned sizes end on one edge,
/// and Ask's written answers use it too.
@Test func sizesHaveOneRuleAppWide() {
    #expect(UInt64(33_000_000_000).bytesText == "33.0 GB")
    #expect(UInt64(29_300_000_000).bytesText == "29.3 GB")
    #expect(UInt64(57_230_000_000).bytesText == "57.2 GB")
    #expect(UInt64(169_000_000_000).bytesText == "169 GB")
    #expect(UInt64(99_960_000_000).bytesText == "100 GB")
    #expect(UInt64(512_000_000).bytesText == "512 MB")
    #expect(UInt64(512).bytesText == "512 bytes")
    #expect(AskTools.size(57_230_000_000) == UInt64(57_230_000_000).bytesText)
}
