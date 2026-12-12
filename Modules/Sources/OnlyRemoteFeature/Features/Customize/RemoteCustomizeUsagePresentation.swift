import Foundation
import RemoteCore

/// What a placed Agent Usage module shows, derived from the Codex or Claude Usage tab's state.
struct RemoteCustomizeUsagePresentation: Equatable, Sendable {
    struct Window: Equatable, Sendable {
        /// 0...100, already clamped by the DTO.
        var remainingPercent: Int
        var resetAt: Date?

        var fraction: Double { Double(remainingPercent) / 100 }
        /// Below 20% left the module turns red, as in OnlyControl.
        var isLow: Bool { remainingPercent < 20 }
    }

    enum Status: Equatable, Sendable {
        case ready
        case loading
        /// `title` is the owning tab's error title, for example "Update OnlySwitch" on an older Mac.
        case failed(title: String)
    }

    var agent: RemoteCustomizeAgent
    var session: Window?
    var weekly: Window?
    var status: Status
    /// The last data is shown, but the latest refresh failed.
    var isStale: Bool
    var isRefreshing = false

    var title: String { agent.title }

    /// Tapping refreshes only outside edit mode.
    static func accessibilityHint(isEditing: Bool) -> String? {
        isEditing ? nil : String(localized: "Refresh")
    }

    static func codex(_ state: RemoteCodexUsageFeature.State) -> Self {
        make(.codex,
             session: state.snapshot?.session.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             weekly: state.snapshot?.weekly.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             hasSnapshot: state.snapshot != nil,
             isLoading: state.isLoading,
             errorTitle: state.error?.title)
    }

    static func claude(_ state: RemoteClaudeUsageFeature.State) -> Self {
        make(.claude,
             session: state.snapshot?.session.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             weekly: state.snapshot?.weekly.map { Window(remainingPercent: $0.remainingPercent, resetAt: $0.resetAt) },
             hasSnapshot: state.snapshot != nil,
             isLoading: state.isLoading,
             errorTitle: state.error?.title)
    }

    /// "Session (5-hour) 73% left". Both arguments are `String`, so the key is "%@ %@%% left".
    static func windowText(_ title: String, _ window: Window) -> String {
        let percent = window.remainingPercent.formatted()
        return String(localized: "\(title) \(percent)% left")
    }

    var accessibilityValue: String {
        switch status {
        case .loading:
            return String(localized: "Loading")
        case let .failed(title):
            return title
        case .ready:
            var parts = [
                session.map { Self.windowText(String(localized: "Session (5-hour)"), $0) },
                weekly.map { Self.windowText(String(localized: "Weekly"), $0) },
            ].compactMap { $0 }
            if parts.isEmpty { parts.append(String(localized: "Unavailable")) }
            if isRefreshing { parts.append(String(localized: "Loading")) }
            if isStale { parts.append(String(localized: "Showing the last successful update")) }
            return parts.joined(separator: ", ")
        }
    }

    private static func make(
        _ agent: RemoteCustomizeAgent,
        session: Window?,
        weekly: Window?,
        hasSnapshot: Bool,
        isLoading: Bool,
        errorTitle: String?
    ) -> Self {
        let status: Status
        if hasSnapshot {
            status = .ready
        } else if let errorTitle {
            status = .failed(title: errorTitle)
        } else {
            // Not requested yet or in flight; the root makes the tab visible while the module is placed.
            status = .loading
        }
        return .init(agent: agent, session: session, weekly: weekly, status: status,
                     isStale: hasSnapshot && errorTitle != nil, isRefreshing: hasSnapshot && isLoading)
    }
}
