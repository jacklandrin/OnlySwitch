import Foundation
import Sharing

/// Where the selected model's requests go, so consent can name it. The host is part of the identity.
public struct ModelDestination: Equatable, Sendable {
    public let id: String
    public let displayName: String
    /// The host is this Mac.
    private(set) var isThisMac = false

    /// Where requests for this model really go. Ollama passes models with such a name on to its cloud, so the same host is
    /// another destination then, with a consent of its own.
    public func serving(_ model: String) -> Self {
        guard isThisMac || id.hasPrefix(ModelProvider.ollama.rawValue + "|"), model.lowercased().hasSuffix("cloud") else { return self }
        return Self(id: id + "|cloud", displayName: "\(displayName) → Ollama Cloud")
    }

    /// Nothing leaves this Mac.
    public var isLocal: Bool { isThisMac }

    @available(macOS 26.0, *)
    public static func current() -> Self? {
        @Shared(.currentAIModel) var model
        return model?.modelProvider.map { of($0) }
    }

    /// For a provider other than the selected one, with its host as set now.
    @available(macOS 26.0, *)
    public static func of(_ provider: ModelProvider) -> Self {
        @Shared(.openAIHost) var openAIHost
        @Shared(.ollamaUrl) var ollamaURL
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
        let bare = url?.host?.lowercased() ?? ""
        let isThisMac = ["localhost", "::1", "[::1]"].contains(bare) || bare.wholeMatch(of: /127(\.\d{1,3}){3}/) != nil
        return .init(id: "\(provider.rawValue)|\(host)", displayName: "\(name) (\(host))", isThisMac: isThisMac)
    }
}
