import Foundation

/// The coding agent an Agent Usage module reports on.
/// Raw values are part of the persisted `usage.<rawValue>` ids (same as OnlyControl on macOS); never rename.
enum RemoteCustomizeAgent: String, CaseIterable, Hashable, Sendable {
    case codex, claude

    var title: String {
        switch self {
        case .codex: String(localized: "Codex")
        case .claude: String(localized: "Claude")
        }
    }

    /// Template brand logo shared with the Codex and Claude Usage tabs.
    var imageName: String {
        switch self {
        case .codex: RemoteCodexUsagePresentation.tabImageName
        case .claude: RemoteClaudeUsagePresentation.tabImageName
        }
    }
}
