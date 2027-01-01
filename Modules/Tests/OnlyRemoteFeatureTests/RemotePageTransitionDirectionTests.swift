import Testing
@testable import OnlyRemoteFeature

struct RemotePageTransitionDirectionTests {
    private let allPages = RemoteAppPage.allCases.map { $0 }

    @Test(arguments: [
        (from: RemoteAppPage.controls, to: RemoteAppPage.trackpad, expected: RemotePageTransitionDirection.forward),
        (from: .controls, to: .aphrodite, expected: .forward),
        (from: .soundMixer, to: .claudeUsage, expected: .forward),
        (from: .menuBarSpacing, to: .homeAssistant, expected: .forward),
        (from: .aphrodite, to: .controls, expected: .backward),
        (from: .screenshots, to: .systemMonitor, expected: .backward),
    ])
    func directionFollowsPageOrder(from: RemoteAppPage, to: RemoteAppPage, expected: RemotePageTransitionDirection) {
        #expect(RemotePageTransitionDirection.between(from, to, in: allPages) == expected)
    }

    @Test func usesSuppliedOrderRatherThanAllCases() {
        // In allCases aphrodite comes after controls; the supplied order puts it first.
        let pages: [RemoteAppPage] = [.aphrodite, .controls, .trackpad]
        #expect(RemotePageTransitionDirection.between(.controls, .aphrodite, in: pages) == .backward)
        #expect(RemotePageTransitionDirection.between(.aphrodite, .trackpad, in: pages) == .forward)
    }

    @Test func usesVisiblePagesWhenSomeAreHidden() {
        var configuration = RemoteTabConfiguration()
        configuration.setVisibility(false, for: .trackpad)
        configuration.setVisibility(false, for: .systemMonitor)
        let pages = configuration.visiblePages
        #expect(RemotePageTransitionDirection.between(.controls, .soundMixer, in: pages) == .forward)
        #expect(RemotePageTransitionDirection.between(.soundMixer, .controls, in: pages) == .backward)
    }

    @Test func fallsBackToAllCasesWhenAPageIsMissing() {
        // trackpad is not in the list, so the canonical order decides.
        let pages: [RemoteAppPage] = [.aphrodite, .controls]
        #expect(RemotePageTransitionDirection.between(.trackpad, .aphrodite, in: pages) == .forward)
        #expect(RemotePageTransitionDirection.between(.aphrodite, .trackpad, in: pages) == .backward)
        #expect(RemotePageTransitionDirection.between(.trackpad, .controls, in: []) == .backward)
    }
}
