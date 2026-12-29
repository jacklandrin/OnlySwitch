import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarSecondRowTests {
    private let session = MenuBarInteractionSession()
    private let native = VisibilitySpy()
    private let legacy = VisibilitySpy()

    private func coordinator(major: Int = 27) -> MenuBarIconHidingCoordinator {
        MenuBarIconHidingCoordinator(
            operatingSystemMajorVersion: { major },
            nativeApplier: native,
            legacyApplier: legacy,
            visibleItemResolver: native
        )
    }

    @Test("Second row requires explicit opt-in on a supported system")
    func resolveStyle() {
        #expect(MenuBarExpansionStyle.resolve(nil, major: 27) == .inline)
        #expect(MenuBarExpansionStyle.resolve("unknown", major: 27) == .inline)
        #expect(MenuBarExpansionStyle.resolve("inline", major: 26) == .inline)
        #expect(MenuBarExpansionStyle.resolve("secondRow", major: 14) == .inline)
        #expect(MenuBarExpansionStyle.resolve("secondRow", major: 15) == .secondRow)
        #expect(MenuBarExpansionStyle.resolve("secondRow", major: 27) == .secondRow)
    }

    @Test("The collapsed second row divider points up when open and down when closed")
    func secondRowDividerSymbol() {
        #expect(MenuBarExpansionStyle.secondRow.dividerSymbol(collapsed: true, panelVisible: true) == "chevron.up")
        #expect(MenuBarExpansionStyle.secondRow.dividerSymbol(collapsed: true, panelVisible: false) == "chevron.down")
    }

    @Test("An expanded bar keeps the original divider image in second row mode", arguments: [false, true])
    func expandedDividerSymbol(panelVisible: Bool) {
        #expect(MenuBarExpansionStyle.secondRow.dividerSymbol(collapsed: false, panelVisible: panelVisible) == nil)
    }

    @Test("Inline mode keeps the original divider image", arguments: [false, true], [false, true])
    func inlineDividerSymbol(collapsed: Bool, panelVisible: Bool) {
        #expect(MenuBarExpansionStyle.inline.dividerSymbol(collapsed: collapsed, panelVisible: panelVisible) == nil)
    }

    @Test("The divider redraws after confirmed visibility changes, including temporary reveals")
    func dividerFollowsActualVisibility() async throws {
        let controller = coordinator()
        let provider = HideMenubarIconsSwitch(transition: { _ in }, persistedState: false)
        let row = MenuBarSecondRowController(coordinator: controller, provider: provider, anchor: { nil })
        var states: [Bool] = []
        row.onDividerChange = { states.append(controller.appliedCollapse == true) }
        try await controller.setCollapsed(true)
        let id = session.begin()
        try await controller.temporary(false, id: id, session: session)
        try await controller.temporary(true, id: id, session: session)
        try await controller.setCollapsed(false)
        #expect(states == [true, false, true, false])
        withExtendedLifetime(row) {}
    }

    @Test("Only left clicks in second-row mode toggle the panel",
          arguments: [false, true], [false, true])
    func routesDividerClicks(secondRow: Bool, rightClick: Bool) {
        #expect(StatusBarController.secondRowClick(
            secondRow: secondRow, rightClick: rightClick
        ) == (secondRow && !rightClick))
    }

    @Test("Invalidating or replacing a session rejects its old callbacks")
    func sessionLifetime() {
        let first = session.begin()
        #expect(session.accepts(first))
        session.invalidate()
        #expect(!session.accepts(first))
        let second = session.begin()
        let third = session.begin()
        #expect(!session.accepts(first))
        #expect(!session.accepts(second))
        #expect(session.accepts(third))
    }

    @Test func dismissDuringLookupDoesNotTakeOverVisibility() {
        let id = session.begin()
        #expect(session.isActivating == false)
        session.invalidate()
        #expect(session.startActivation(id) == nil)
        #expect(session.isActivating == false)
    }

    @Test func newActivationReplacesEarlier() throws {
        let presentation = session.begin()
        let first = try #require(session.startActivation(presentation))
        #expect(session.acceptsActivation(first))
        let second = try #require(session.startActivation(presentation))
        #expect(session.acceptsActivation(first) == false)
        #expect(session.acceptsActivation(second))
        #expect(session.current == presentation)
    }

    @Test func endingStaleActivationKeepsCurrentOne() throws {
        let presentation = session.begin()
        let first = try #require(session.startActivation(presentation))
        let second = try #require(session.startActivation(presentation))
        session.endActivation(first)
        #expect(session.acceptsActivation(second))
        session.endActivation(second)
        #expect(session.isActivating == false)
        #expect(session.current == presentation)
    }

    @Test func activationOutlivesDismissedPresentation() throws {
        let token = try #require(session.startActivation(session.begin()))
        session.endPresentation()
        #expect(session.current == nil)
        #expect(session.isActivating)
        #expect(session.acceptsActivation(token))
    }

    @Test func invalidateEndsBoth() throws {
        let token = try #require(session.startActivation(session.begin()))
        session.invalidate()
        #expect(session.current == nil)
        #expect(session.isActivating == false)
        #expect(session.acceptsActivation(token) == false)
    }

    @Test("During a temporary reveal the divider points up only while the row is visible")
    func revealedDividerPointsUpWhileRowIsVisible() {
        let style = MenuBarExpansionStyle.secondRow
        #expect(style.dividerSymbol(collapsed: false, panelVisible: true, revealing: true) == "chevron.up")
        #expect(style.dividerSymbol(collapsed: false, panelVisible: false, revealing: true) == nil)
    }

    struct MarkerCase: Sendable {
        var rightClick = false
        var secondRow = true
        let presented: Bool
        let activating: Bool
        let expected: MenuBarSecondRowController.MarkerClick
    }

    @Test(arguments: [
        MarkerCase(presented: true, activating: false, expected: .close),
        MarkerCase(presented: true, activating: true, expected: .close),
        MarkerCase(presented: false, activating: true, expected: .ignore),
        MarkerCase(presented: false, activating: false, expected: .open),
        MarkerCase(rightClick: true, presented: false, activating: true, expected: .collapse),
        MarkerCase(rightClick: true, presented: true, activating: true, expected: .collapse),
        MarkerCase(rightClick: true, presented: false, activating: false, expected: .passThrough),
        MarkerCase(secondRow: false, presented: false, activating: false, expected: .passThrough)
    ])
    func markerClick(_ value: MarkerCase) {
        #expect(MenuBarSecondRowController.markerClick(
            rightClick: value.rightClick, secondRow: value.secondRow,
            presented: value.presented, activating: value.activating
        ) == value.expected)
    }

    @Test("Once a reveal was requested, closing the row leaves its task to collapse again")
    func dismissal() {
        #expect(MenuBarSecondRowController.dismissal(revealing: false) == .cancelAll)
        #expect(MenuBarSecondRowController.dismissal(revealing: true) == .hideRow)
    }

    @Test func repeatedCollapseKeepsOriginalInventory() async throws {
        let controller = coordinator()
        var snapshots = 0
        controller.prepareInventory = { allowed in
            #expect(allowed == ["app"])
            snapshots += 1
            return []
        }
        try await controller.setCollapsed(true)
        try await controller.setCollapsed(true)
        #expect(snapshots == 1)
        try await controller.setCollapsed(false)
        try await controller.setCollapsed(true)
        #expect(snapshots == 2)
    }

    @Test("The native allowlist is available only while collapsed")
    func nativeCollapseAllowlist() async throws {
        let controller = coordinator()
        #expect(controller.collapseAllowlist == nil)
        try await controller.setCollapsed(true)
        #expect(controller.collapseAllowlist == ["app"])
        // A repeated collapse keeps the allowlist that was actually applied.
        native.visibleItems.allowedBundleIdentifiers = ["other"]
        try await controller.setCollapsed(true)
        #expect(controller.collapseAllowlist == ["app"])
        try await controller.setCollapsed(false)
        #expect(controller.collapseAllowlist == nil)
        try await controller.setCollapsed(true)
        #expect(controller.collapseAllowlist == ["other"])
    }

    @Test("The legacy spacer has no allowlist")
    func legacyCollapseAllowlist() async throws {
        let controller = coordinator(major: 26)
        try await controller.setCollapsed(true)
        #expect(controller.appliedCollapse == true)
        #expect(controller.collapseAllowlist == nil)
    }

    @Test("A collapse that fails or is rolled back leaves no allowlist", arguments: [false, true])
    func failedCollapseAllowlist(rolledBack: Bool) async {
        let controller = coordinator()
        if rolledBack {
            controller.controlsVisible = { false }
        } else {
            native.collapseError = .nativeOperationFailed
        }
        await #expect(throws: MenuBarIconHidingError.self) {
            try await controller.setCollapsed(true)
        }
        #expect(controller.collapseAllowlist == nil)
    }

    @Test("Losing the OnlySwitch controls clears the allowlist")
    func controlLossAllowlist() async throws {
        let controller = coordinator()
        controller.controlsPresent = { false }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()
        #expect(controller.collapseAllowlist == ["app"])
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == false)
        #expect(controller.collapseAllowlist == nil)
    }

    @Test("Native visibility is checked after activation and only when collapsing")
    func nativeControlsRemainVisible() async throws {
        let controller = coordinator()
        var checks = 0
        controller.controlsVisible = { [native] in
            checks += 1
            #expect(native.requests == [.collapse(native.visibleItems)])
            return true
        }

        try await controller.setCollapsed(true)
        #expect(controller.appliedCollapse == true)
        try await controller.setCollapsed(false)
        #expect(checks == 1)
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
    }

    @Test("Missing OnlySwitch controls roll back the assertion and allow a fresh attempt")
    func missingControlsRollBackAndRetry() async throws {
        let controller = coordinator()
        let item = MenuBarRowItem(bundle: "hidden", key: "menu", pid: 7, name: "Example", display: 1)
        var published: [MenuBarRowItem] = []
        controller.prepareInventory = { _ in [item] }
        controller.publishInventory = { published.append(contentsOf: $0) }
        controller.controlsVisible = { false }

        do {
            try await controller.setCollapsed(true)
            Issue.record("Expected a missing marker to reject the native collapse")
        } catch MenuBarIconHidingError.invalidMarkerPosition {}

        #expect(controller.appliedCollapse == false)
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
        #expect(published.isEmpty)
        controller.controlsVisible = { true }
        try await controller.setCollapsed(true)
        #expect(controller.appliedCollapse == true)
        #expect(native.requests == [.collapse(native.visibleItems), .expand, .collapse(native.visibleItems)])
        #expect(published == [item])
        #expect(legacy.requests.isEmpty)
    }

    @Test("Late loss of OnlySwitch controls rolls back once and clears the second row")
    func lateControlLoss() async throws {
        let controller = coordinator()
        let item = MenuBarRowItem(bundle: "hidden", key: "menu", pid: 7, name: "Example", display: 1)
        var inventory: [MenuBarRowItem] = []
        var losses = 0
        controller.prepareInventory = { _ in [item] }
        controller.publishInventory = { inventory = $0 }
        controller.controlsVisible = { true }
        controller.controlsPresent = { true }
        controller.onControlLoss = { losses += 1 }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()

        controller.controlsPresent = { false }
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == true)
        #expect(inventory == [item])
        #expect(losses == 0)

        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == false)
        #expect(inventory.isEmpty)
        #expect(losses == 1)
        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()
        #expect(losses == 1)
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
        #expect(legacy.requests.isEmpty)
    }

    @Test("A successful sample or a new collapse clears the previous missing sample",
          arguments: [false, true])
    func controlLossRequiresConsecutiveMissesInOneCollapse(recollapse: Bool) async throws {
        let controller = coordinator()
        var losses = 0
        controller.controlsVisible = { true }
        controller.controlsPresent = { false }
        controller.onControlLoss = { losses += 1 }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()
        if recollapse {
            try await controller.setCollapsed(false)
            try await controller.setCollapsed(true)
        } else {
            controller.controlsPresent = { true }
            await controller.verifyControlVisibility()
            controller.controlsPresent = { false }
        }
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == true)
        #expect(losses == 0)
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == false)
        #expect(losses == 1)
    }

    @Test("An expanded bar never polls for collapsed controls")
    func expandedSkipsControlMonitoring() async throws {
        let controller = coordinator()
        controller.controlsPresent = {
            Issue.record("Unexpected visibility poll while expanded")
            return false
        }
        controller.onControlLoss = { Issue.record("Unexpected loss while expanded") }
        try await controller.setCollapsed(false)
        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()
        #expect(native.requests == [.expand])
    }

    @Test("Spacer collapse skips native control verification")
    func legacySkipsNativeCheck() async throws {
        let controller = coordinator(major: 26)
        controller.controlsVisible = {
            Issue.record("The legacy spacer must not require a native visibility check")
            return false
        }
        controller.controlsPresent = {
            Issue.record("Unexpected visibility poll for a legacy spacer")
            return false
        }
        controller.onControlLoss = { Issue.record("Unexpected loss for a legacy spacer") }
        try await controller.setCollapsed(true)
        await controller.verifyControlVisibility()
        await controller.verifyControlVisibility()
        #expect(controller.appliedCollapse == true)
        #expect(legacy.requests == [.collapse(.empty)])
        #expect(native.requests.isEmpty)
    }

    @Test("Changes to allowed apps or system items during discovery prevent activation",
          arguments: [false, true])
    func rejectsStaleAllowlist(changeSystemItems: Bool) async throws {
        let controller = coordinator()
        controller.prepareInventory = { [native] allowed in
            #expect(allowed == ["app"])
            if changeSystemItems {
                native.visibleItems.allowedSystemItemIdentifiers = [MBSystemItemIdentifier.clock.rawValue]
            } else {
                native.visibleItems.allowedBundleIdentifiers.append("newly-visible")
            }
            return []
        }
        do {
            try await controller.setCollapsed(true)
            Issue.record("Expected a stale allowlist to prevent activation")
        } catch is MenuBarIconHidingError {}
        #expect(native.requests.isEmpty)
        #expect(legacy.requests.isEmpty)
        #expect(controller.appliedCollapse != true)
    }

    @Test func onlyCurrentOwnerCanClearAHiddenState() async {
        let provider = HideMenubarIconsSwitch(transition: { _ in }, persistedState: true)
        let owner = UUID()
        provider.installTransition(owner: owner) { _ in }
        provider.recoverMissingControls(owner: UUID())
        #expect(await provider.currentStatus())
        provider.recoverMissingControls(owner: owner)
        #expect(await provider.currentStatus() == false)
    }

    @Test func failedCollapseDiscardsPreparedSnapshots() async {
        let controller = coordinator()
        var pending = false
        controller.prepareInventory = { _ in
            pending = true
            return []
        }
        controller.publishInventory = { items in
            #expect(items.isEmpty)
            pending = false
        }
        native.collapseError = .nativeOperationFailed
        await #expect(throws: MenuBarIconHidingError.nativeOperationFailed) {
            try await controller.setCollapsed(true)
        }
        #expect(!pending)
    }

    @Test func failedStartupDoesNotErasePendingRestore() async {
        let controller = coordinator()
        let provider = HideMenubarIconsSwitch(transition: { state in
            try await controller.setCollapsed(state)
        }, persistedState: true)
        provider.isButtonPositionValid = { true }
        provider.isActuallyExpanded = { controller.appliedCollapse == false }
        native.collapseError = .nativeOperationFailed
        do {
            try await provider.operateSwitch(isOn: true)
            Issue.record("Expected an unavailable assertion")
        } catch {}
        #expect(await provider.currentStatus())
    }

    @Test func failedExplicitTakeoverReconcilesExpandedState() async throws {
        let controller = coordinator()
        let provider = HideMenubarIconsSwitch(transition: { state in
            try await controller.setCollapsed(state)
        }, persistedState: false)
        provider.isButtonPositionValid = { true }
        provider.isActuallyExpanded = { controller.appliedCollapse == false }
        try await provider.operateSwitch(isOn: true)
        let id = session.begin()
        try await controller.temporary(false, id: id, session: session)
        #expect(await provider.currentStatus())
        native.collapseError = .nativeOperationFailed
        do {
            try await provider.operateSwitch(isOn: true)
            Issue.record("Expected an unavailable assertion")
        } catch {}
        #expect(await provider.currentStatus() == false)
    }

    @Test("Stale sessions cannot expand or restore visibility", arguments: [false, true])
    func staleSession(collapsed: Bool) async throws {
        let coordinator = coordinator()
        let stale = session.begin()
        let current = session.begin()
        do {
            try await coordinator.temporary(collapsed, id: stale, session: session)
            Issue.record("Expected cancellation for the stale session")
        } catch is CancellationError {}

        #expect(native.requests.isEmpty)
        #expect(legacy.requests.isEmpty)
        #expect(session.accepts(current))
    }

    @Test("Temporary expansion and restoration use the selected backend", arguments: [26, 27])
    func expandAndRestore(major: Int) async throws {
        let coordinator = coordinator(major: major)
        let id = session.begin()
        try await coordinator.temporary(false, id: id, session: session)
        try await coordinator.temporary(true, id: id, session: session)

        if major == 27 {
            #expect(native.requests == [.expand, .collapse(native.visibleItems)])
            #expect(legacy.requests.isEmpty)
        } else {
            #expect(legacy.requests == [.expand, .collapse(.empty)])
            #expect(native.requests.isEmpty)
        }
    }

    @Test("Failed restoration releases the transition gate for explicit expansion", .timeLimit(.minutes(1)))
    func failedRestoreReleasesGate() async throws {
        let coordinator = coordinator()
        let id = session.begin()
        native.collapseError = .nativeOperationFailed
        do {
            try await coordinator.temporary(true, id: id, session: session)
            Issue.record("Expected native restoration to fail")
        } catch MenuBarIconHidingError.nativeOperationFailed {}

        try await coordinator.setCollapsed(false)
        #expect(native.requests == [.collapse(native.visibleItems), .expand])
        #expect(legacy.requests.isEmpty)
    }
}

@MainActor
final class VisibilitySpy: MenuBarVisibilityApplying, MenuBarVisibleItemResolving {
    enum Request: Equatable {
        case expand
        case collapse(MenuBarVisibleItems)
    }

    var visibleItems = MenuBarVisibleItems(allowedBundleIdentifiers: ["app"], allowedSystemItemIdentifiers: [])
    private(set) var requests: [Request] = []
    var collapseError: MenuBarIconHidingError?
    /// Run while the request is still in progress.
    var onExpand: (() async -> Void)?
    var onCollapse: (() async -> Void)?

    func itemsToKeepVisible() throws -> MenuBarVisibleItems { visibleItems }

    func applyCollapse(allowing items: MenuBarVisibleItems) async throws {
        requests.append(.collapse(items))
        await onCollapse?()
        if let collapseError { throw collapseError }
    }

    func applyExpansion() async {
        requests.append(.expand)
        await onExpand?()
    }
}
