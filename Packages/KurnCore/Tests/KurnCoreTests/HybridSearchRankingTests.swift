import Testing
@testable import KurnCore

struct HybridSearchRankingTests {
    @Test func aLongWordAlsoMatchesByItsBeginning() {
        #expect(HybridSearchRanking.terms("Relocating soon") == ["relocating", "soon", "~reloc"])
        #expect(HybridSearchRanking.bm25Order(query: "relocating", texts: ["the budget", "the relocation"]) == [1])
        // The whole word still wins over a shared beginning.
        #expect(HybridSearchRanking.bm25Order(query: "relocating", texts: ["the relocation", "the relocating"]) == [1, 0])
    }

    @Test func accentsAreIgnoredAndNumbersMatchWhole() {
        #expect(HybridSearchRanking.bm25Order(query: "alvara", texts: ["o cartaz", "o alvará"]) == [1])
        #expect(HybridSearchRanking.terms("450000") == ["450000"])
        // A five-letter word is not taken for the beginning of a longer one.
        #expect(HybridSearchRanking.bm25Order(query: "reloc", texts: ["relocation"]).isEmpty)
    }
}
