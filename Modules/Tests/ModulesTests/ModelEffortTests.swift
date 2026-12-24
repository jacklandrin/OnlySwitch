import CodexKit
import Foundation
import Testing
@testable import OnlyAgent

/// Which models are asked for less effort. A model that refuses the parameter fails the whole request, and nothing is
/// sent twice, so whatever is not documented to accept it gets none.
/// Gemini and Ollama have no rule, because their clients cannot send a level: see `ModelGenerationRequest.effort`.
struct ModelEffortTests {
    private static let official = "api.openai.com"

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    private func json(_ body: [String: Any]) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    @Test func requestsAskForNoEffortByDefault() {
        let request = ModelGenerationRequest(
            provider: .claude, model: "claude-opus-5-6", purpose: .screenGuide, systemInstructions: "", prompt: "", maximumOutputTokens: 1
        )
        #expect(request.effort == nil)
    }

    // MARK: Claude (https://platform.claude.com/docs/en/build-with-claude/effort)

    @Test(arguments: [
        "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5",
        "claude-fable-5-1", "claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-opus-4-8", "claude-opus-4-7",
        "claude-opus-4-6", "claude-sonnet-4-6",
    ])
    func claudeModelsThatAcceptIt(model: String) {
        #expect(ClaudeLive.effort(.low, model: model) == "low")
        #expect(ClaudeLive.effort(nil, model: model) == nil)
    }

    @Test(arguments: [
        "claude-haiku-4-5-20251001", "claude-haiku-4-5", "claude-sonnet-4-5-20250929", "claude-3-7-sonnet-20250219",
        "claude-opus-9", "claude-opus-5-6-preview", "claude", "",
    ])
    func otherClaudeModelsGetNone(model: String) {
        #expect(ClaudeLive.effort(.low, model: model) == nil)
    }

    @Test func claudeSendsItInTheOutputConfig() throws {
        func body(_ model: String, _ effort: ModelGenerationEffort?) throws -> String {
            try json(ClaudeLive.requestBody(
                model: model, prompt: "Q", systemInstructions: "S", maximumOutputTokens: 4096, images: [], effort: effort
            ))
        }
        let rest = #""max_tokens":4096,"messages":[{"content":"Q","role":"user"}],"model":"#
        let end = #","stream":true,"system":"S"}"#
        #expect(try body("claude-opus-5-6", nil) == "{" + rest + #""claude-opus-5-6""# + end)
        #expect(try body("claude-haiku-4-5-20251001", .low) == "{" + rest + #""claude-haiku-4-5-20251001""# + end)
        #expect(try body("claude-opus-5-6", .low)
            == #"{"max_tokens":4096,"messages":[{"content":"Q","role":"user"}],"model":"claude-opus-5-6","# +
            #""output_config":{"effort":"low"},"stream":true,"system":"S"}"#)
    }

    // MARK: OpenAI (https://developers.openai.com/api/docs/models/<model>)

    /// All of them think with medium effort unless told otherwise.
    @Test(arguments: [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna",
        "gpt-5.6", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5",
    ])
    func openAIModelsThatAcceptIt(model: String) {
        #expect(OpenAILive.reasoningEffort(.low, model: model, host: Self.official) == .low)
        #expect(OpenAILive.reasoningEffort(nil, model: model, host: Self.official) == nil)
    }

    /// GPT-5.4 and 5.2 accept it, but do not reason unless asked, so "low" would make them slower.
    @Test(arguments: ["gpt-5.4", "gpt-5.2", "gpt-4.1", "gpt-4.1-mini", "gpt-9", "gpt-6-luna-preview", "o3", ""])
    func otherOpenAIModelsGetNone(model: String) {
        #expect(OpenAILive.reasoningEffort(.low, model: model, host: Self.official) == nil)
    }

    /// The host can be any compatible server, which may know the model's name but not the parameter.
    @Test(arguments: [
        ("", true), ("https://api.openai.com", true), ("https://api.openai.com/v1", true),
        ("openrouter.ai/api/v1", false), ("http://localhost:1234/v1", false), ("api.openai.com.example.org", false),
        ("https://example.org/api.openai.com", false),
    ])
    func onlyOpenAIItselfIsKnownToAcceptIt(host: String, isSent: Bool) {
        #expect(OpenAILive.reasoningEffort(.low, model: "gpt-6-luna", host: host) == (isSent ? .low : nil))
    }

    @Test func openAISendsItAsReasoningEffort() throws {
        func body(_ model: String, _ effort: ModelGenerationEffort?, tokens: Int? = 4096, host: String = Self.official) throws -> String {
            try json(OpenAILive.requestBody(
                model: model, prompt: "Q", systemInstructions: "S", maximumOutputTokens: tokens, images: [], effort: effort, host: host
            ))
        }
        let messages = #""messages":[{"content":"S","role":"system"},{"content":"Q","role":"user"}],"model":"#
        #expect(try body("gpt-6-luna", nil) == #"{"max_completion_tokens":4096,"# + messages + #""gpt-6-luna"}"#)
        #expect(try body("gpt-4.1", .low) == #"{"max_completion_tokens":4096,"# + messages + #""gpt-4.1"}"#)
        #expect(try body("gpt-6-luna", .low, host: "localhost") == #"{"max_completion_tokens":4096,"# + messages + #""gpt-6-luna"}"#)
        #expect(try body("gpt-6-luna", .low) == #"{"max_completion_tokens":4096,"# + messages + #""gpt-6-luna","reasoning_effort":"low"}"#)
        // The chat, which sets no limit.
        #expect(try body("gpt-6-luna", nil, tokens: nil) == "{" + messages + #""gpt-6-luna"}"#)
    }

    // MARK: Codex

    @Test(arguments: [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna",
        "gpt-5.6-luna",
    ])
    func aTransientCodexRequestCanAskForLess(model: String) {
        #expect(CodexLive.reasoningEffort(.low, model: model, purpose: .screenGuide) == .low)
        #expect(CodexLive.reasoningEffort(nil, model: model, purpose: .screenGuide) == .medium)
    }

    /// CodexKit always sends an effort, so an unknown model gets the one it gets today.
    @Test func anUnknownCodexModelStaysAtMedium() {
        #expect(CodexLive.reasoningEffort(.low, model: "gpt-9", purpose: .screenGuide) == .medium)
    }

    /// Their runtimes are kept for later requests, which would inherit it.
    @Test(arguments: [ModelGenerationPurpose.chat, .agent, .aphrodite])
    func keptCodexRuntimesStayAtMedium(purpose: ModelGenerationPurpose) {
        #expect(CodexLive.reasoningEffort(.low, model: "gpt-6-luna", purpose: purpose) == .medium)
        #expect(CodexLive.reasoningEffort(nil, model: "gpt-6-luna", purpose: purpose) == .medium)
    }
}
