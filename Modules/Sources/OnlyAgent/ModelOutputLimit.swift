import Foundation
import Sharing

/// How long a reply may be asked for. A model that allows less refuses the whole request, so only models documented to
/// allow it are asked for more than the usual.
public enum ModelOutputLimit {
    /// What every model has been asked for so far.
    public static let usual = 4096

    public static func allowed(_ wanted: Int, provider: ModelProvider, model: String) -> Int {
        @Shared(.openAIHost) var host
        return allowed(wanted, provider: provider, model: model, host: host)
    }

    /// `host` matters for OpenAI only: a compatible server may know a model by this name and still allow less.
    static func allowed(_ wanted: Int, provider: ModelProvider, model: String, host: String) -> Int {
        guard wanted > usual else { return wanted }
        let known: Int? = switch provider {
        // Their clients send no limit.
        case .ollama, .codex: wanted
        case .openai: OpenAILive.isOfficial(host: host) ? openAI[model] : nil
        case .gemini: gemini[model]
        case .claude: claude[model]
        }
        return min(wanted, known ?? usual)
    }

    /// https://platform.claude.com/docs/en/about-claude/models/overview
    private static let claude: [String: Int] = limits(128_000, [
        "claude-opus-5-6", "claude-sonnet-5-6", "claude-haiku-5-5", "claude-fable-5-2", "claude-opus-5-5", "claude-sonnet-5-5",
        "claude-fable-5-1", "claude-opus-5", "claude-sonnet-5", "claude-fable-5", "claude-opus-4-8", "claude-opus-4-7",
        "claude-opus-4-6", "claude-sonnet-4-6",
    ]).merging(limits(64_000, ["claude-haiku-4-5-20251001"])) { $1 }

    /// https://developers.openai.com/api/docs/models
    private static let openAI: [String: Int] = limits(128_000, [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna",
        "gpt-5.6", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5", "gpt-5.4", "gpt-5.2",
    ]).merging(limits(32_768, ["gpt-4.1", "gpt-4.1-mini"])) { $1 }

    /// The smallest of them all, for simplicity. https://aistudio.google.com/docs/models
    private static let gemini: [String: Int] = limits(64_000, [
        "gemini-helium", "gemini-4-neon", "gemini-4-hydrogen", "gemini-4-carbon", "gemini-3.8-flash", "gemini-3.6-flash",
        "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.1-pro-preview", "gemini-3-flash-preview", "gemini-2.5-flash-lite",
    ])

    private static func limits(_ tokens: Int, _ models: [String]) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: models.map { ($0, tokens) })
    }
}
