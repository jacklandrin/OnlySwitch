import Foundation
import RemoteCore
import Testing
@testable import OnlyRemoteFeature

struct RemoteCustomizeUsagePresentationTests {
    private static let reset = Date(timeIntervalSince1970: 1_800_000_000)

    private static func codexSnapshot(session: Int?, weekly: Int?) -> RemoteCodexUsageSnapshot {
        .init(account: .init(email: nil, plan: nil),
              session: session.map { .init(remainingPercent: $0, resetAt: reset) },
              weekly: weekly.map { .init(remainingPercent: $0, resetAt: nil) },
              resetCredits: .unavailable, creditBalance: .unavailable, source: .oauth,
              fetchedAt: Date(timeIntervalSince1970: 0), activity: nil)
    }

    private static func claudeSnapshot(session: Int?, weekly: Int?) -> RemoteClaudeUsageSnapshot {
        .init(account: .init(email: nil, plan: nil),
              session: session.map { .init(remainingPercent: $0, resetAt: reset) },
              weekly: weekly.map { .init(remainingPercent: $0, resetAt: nil) },
              models: [], extraUsage: nil, fetchedAt: Date(timeIntervalSince1970: 0))
    }

    @Test func loadsBeforeTheFirstResponse() {
        #expect(RemoteCustomizeUsagePresentation.codex(.init()).status == .loading)
        var loading = RemoteCodexUsageFeature.State()
        loading.isLoading = true
        let presentation = RemoteCustomizeUsagePresentation.codex(loading)
        #expect(presentation.status == .loading)
        #expect(presentation.accessibilityValue == String(localized: "Loading"))
        #expect(RemoteCustomizeUsagePresentation.claude(.init()).status == .loading)
    }

    @Test func aSnapshotShowsBothWindows() {
        var state = RemoteCodexUsageFeature.State()
        state.snapshot = Self.codexSnapshot(session: 73, weekly: 40)
        let presentation = RemoteCustomizeUsagePresentation.codex(state)
        #expect(presentation.status == .ready)
        #expect(presentation.agent == .codex)
        #expect(presentation.title == "Codex")
        #expect(presentation.session == .init(remainingPercent: 73, resetAt: Self.reset))
        #expect(presentation.weekly == .init(remainingPercent: 40, resetAt: nil))
        #expect(presentation.isStale == false)
        let session = RemoteCustomizeUsagePresentation.windowText(String(localized: "Session (5-hour)"), .init(remainingPercent: 73, resetAt: nil))
        let weekly = RemoteCustomizeUsagePresentation.windowText(String(localized: "Weekly"), .init(remainingPercent: 40, resetAt: nil))
        #expect(session == "Session (5-hour) 73% left")
        #expect(presentation.accessibilityValue == "\(session), \(weekly)")
    }

    @Test func aMissingWindowIsLeftOutAndNoWindowsReadsUnavailable() {
        var state = RemoteClaudeUsageFeature.State()
        state.snapshot = Self.claudeSnapshot(session: nil, weekly: 5)
        let weeklyOnly = RemoteCustomizeUsagePresentation.claude(state)
        #expect(weeklyOnly.session == nil)
        #expect(weeklyOnly.accessibilityValue == RemoteCustomizeUsagePresentation.windowText(String(localized: "Weekly"), .init(remainingPercent: 5, resetAt: nil)))
        state.snapshot = Self.claudeSnapshot(session: nil, weekly: nil)
        #expect(RemoteCustomizeUsagePresentation.claude(state).accessibilityValue == String(localized: "Unavailable"))
    }

    @Test func anErrorWithoutDataShowsTheTabsErrorTitle() {
        var codex = RemoteCodexUsageFeature.State()
        codex.error = .upgradeRequired
        #expect(RemoteCustomizeUsagePresentation.codex(codex).status == .failed(title: RemoteCodexUsageErrorPresentation.upgradeRequired.title))
        #expect(RemoteCustomizeUsagePresentation.codex(codex).accessibilityValue == RemoteCodexUsageErrorPresentation.upgradeRequired.title)
        var claude = RemoteClaudeUsageFeature.State()
        claude.error = .disconnected
        #expect(RemoteCustomizeUsagePresentation.claude(claude).status == .failed(title: RemoteClaudeUsageErrorPresentation.disconnected.title))
    }

    @Test func anErrorAfterDataKeepsTheDataAndMarksItStale() {
        var state = RemoteClaudeUsageFeature.State()
        state.snapshot = Self.claudeSnapshot(session: 60, weekly: 80)
        state.error = .unavailable
        let presentation = RemoteCustomizeUsagePresentation.claude(state)
        #expect(presentation.status == .ready)
        #expect(presentation.isStale)
        #expect(presentation.session?.remainingPercent == 60)
    }

    @Test func refreshingKeepsTheLastValuesAndAnnouncesLoading() {
        var codex = RemoteCodexUsageFeature.State()
        codex.snapshot = Self.codexSnapshot(session: 73, weekly: 40)
        codex.isLoading = true
        var claude = RemoteClaudeUsageFeature.State()
        claude.snapshot = Self.claudeSnapshot(session: 60, weekly: 80)
        claude.isLoading = true
        for presentation in [RemoteCustomizeUsagePresentation.codex(codex), .claude(claude)] {
            #expect(presentation.status == .ready)
            #expect(presentation.session != nil)
            #expect(presentation.isRefreshing)
            #expect(presentation.accessibilityValue.hasSuffix(String(localized: "Loading")))
        }
    }

    @Test func staleValuesAnnounceTheFailedUpdateForBothAgents() {
        var codex = RemoteCodexUsageFeature.State()
        codex.snapshot = Self.codexSnapshot(session: 73, weekly: 40)
        codex.error = .upgradeRequired
        var claude = RemoteClaudeUsageFeature.State()
        claude.snapshot = Self.claudeSnapshot(session: 60, weekly: 80)
        claude.error = .unavailable
        for presentation in [RemoteCustomizeUsagePresentation.codex(codex), .claude(claude)] {
            #expect(presentation.status == .ready)
            #expect(presentation.session != nil)
            #expect(presentation.isStale)
            #expect(presentation.isRefreshing == false)
            #expect(presentation.accessibilityValue.hasSuffix(String(localized: "Showing the last successful update")))
        }
    }

    @Test func refreshHintIsOfferedOnlyOutsideEditMode() {
        #expect(RemoteCustomizeUsagePresentation.accessibilityHint(isEditing: false) == String(localized: "Refresh"))
        #expect(RemoteCustomizeUsagePresentation.accessibilityHint(isEditing: true) == nil)
    }

    @Test(arguments: [(19, true), (20, false), (0, true), (100, false)])
    func aWindowIsLowBelowTwentyPercent(percent: Int, isLow: Bool) {
        let window = RemoteCustomizeUsagePresentation.Window(remainingPercent: percent, resetAt: nil)
        #expect(window.isLow == isLow)
        #expect(window.fraction == Double(percent) / 100)
    }
}
