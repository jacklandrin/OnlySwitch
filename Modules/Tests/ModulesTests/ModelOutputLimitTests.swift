import Testing
@testable import OnlyAgent

/// A model that allows less than it is asked for refuses the whole request.
struct ModelOutputLimitTests {
    private func allowed(_ provider: ModelProvider, _ model: String, wanted: Int = 16384, host: String = "api.openai.com") -> Int {
        ModelOutputLimit.allowed(wanted, provider: provider, model: model, host: host)
    }

    @Test(arguments: [
        (ModelProvider.claude, "claude-opus-5-6"), (.claude, "claude-haiku-4-5-20251001"), (.openai, "gpt-6-luna"),
        (.openai, "gpt-4.1-mini"), (.gemini, "gemini-3.8-flash"), (.gemini, "gemini-2.5-flash-lite"),
        // These get no limit at all.
        (.ollama, "anything"), (.codex, "gpt-6-luna"),
    ])
    func aDocumentedModelMayWriteMore(provider: ModelProvider, model: String) {
        #expect(allowed(provider, model) == 16384)
    }

    @Test(arguments: [
        (ModelProvider.claude, "claude-3-haiku-20240307"), (.claude, ""), (.openai, "gpt-4o"), (.openai, "gpt-9"), (.gemini, "gemini-2.0-flash"),
    ])
    func anyOtherStaysAtTheUsual(provider: ModelProvider, model: String) {
        #expect(allowed(provider, model) == 4096)
    }

    @Test func neverMoreThanTheDocumentedLimit() {
        #expect(allowed(.openai, "gpt-4.1", wanted: 100_000) == 32_768)
        #expect(allowed(.claude, "claude-opus-5-6", wanted: 1_000_000) == 128_000)
    }

    @Test func aSmallerWishIsLeftAlone() {
        for provider in ModelProvider.allCases { #expect(allowed(provider, "x", wanted: 4096) == 4096 && allowed(provider, "x", wanted: 100) == 100) }
    }

    @Test(arguments: [("", 16384), ("https://api.openai.com/v1", 16384), ("localhost:1234", 4096), ("openrouter.ai/api/v1", 4096)])
    func aCompatibleServerIsNotOpenAI(host: String, expected: Int) {
        #expect(allowed(.openai, "gpt-6-luna", host: host) == expected)
    }
}
