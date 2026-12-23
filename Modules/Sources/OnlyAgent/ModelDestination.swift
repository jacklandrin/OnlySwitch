import Foundation
import Sharing

/// Where the selected model's requests go, so consent can name it. The host is part of the identity.
public struct ModelDestination: Equatable, Sendable {
    public let id: String
    public let displayName: String

    @available(macOS 26.0, *)
    public static func current() -> Self? {
        @Shared(.currentAIModel) var model
        @Shared(.openAIHost) var openAIHost
        @Shared(.ollamaUrl) var ollamaURL
        guard let provider = model?.modelProvider else { return nil }
        return make(provider: provider, openAIHost: openAIHost, ollamaURL: ollamaURL)
    }

    static func make(provider: ModelProvider, openAIHost: String, ollamaURL: String) -> Self {
        switch provider {
        case .openai: hosted("OpenAI", provider, address: openAIHost.isEmpty ? "api.openai.com" : openAIHost)
        case .ollama: hosted("Ollama", provider, address: ollamaURL)
        case .codex: .init(id: provider.rawValue, displayName: "Codex (OpenAI)")
        case .gemini: .init(id: provider.rawValue, displayName: "Gemini")
        case .claude: .init(id: provider.rawValue, displayName: "Claude")
        }
    }

    private static func hosted(_ name: String, _ provider: ModelProvider, address: String) -> Self {
        let url = URL(string: address.contains("://") ? address : "https://\(address)")
        let host = url?.host.map { host in url?.port.map { "\(host):\($0)" } ?? host } ?? address
        return .init(id: "\(provider.rawValue)|\(host)", displayName: "\(name) (\(host))")
    }
}
