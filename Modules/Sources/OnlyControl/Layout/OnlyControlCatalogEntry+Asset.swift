import Foundation

public extension OnlyControlCatalogEntry {
    /// Brand logo in the app asset catalog, drawn as a template and preferred over `symbolName`.
    /// Uses the same assets as the Claude and Codex usage tabs.
    var assetName: String? {
        guard case let .agentUsage(agent) = kind else { return nil }
        switch agent {
        case .claude: return "claude_logo"
        case .codex: return "openai_logo"
        }
    }
}
