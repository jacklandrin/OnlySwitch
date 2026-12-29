import CoreGraphics
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarActivationRunnerTests {
    private let app = MenuBarRowItem(bundle: "com.example.app", key: "menu", pid: 42, name: "Example", display: 1)
    private let other = MenuBarRowItem(bundle: "com.example.other", key: "menu", pid: 43, name: "Other", display: 1)
    private let system = MenuBarRowItem(
        bundle: MenuBarSystemItem.agentBundle, key: "id:com.apple.menuextra.sound", pid: 44, name: "Sound", display: 1
    )

    // MARK: Direct path

    @Test("A direct press never touches visibility",
          arguments: [MenuBarRowAX.ActivationResult.finished, .unconfirmed])
    func directPathKeepsRow(result: MenuBarRowAX.ActivationResult) async throws {
        let fixture = try await RunnerFixture()
        fixture.results = [result]
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.presses == [.init(app)])
        #expect(fixture.native.requests == [fixture.nativeCollapse])
        #expect(fixture.reveals == 0)
        #expect(fixture.leaves == 0)
    }

    @Test func directSecondaryUnavailableKeepsRow() async throws {
        let fixture = try await RunnerFixture()
        fixture.results = [.unavailable]
        #expect(try await fixture.run(app, secondary: true) == .kept)
        #expect(fixture.presses == [.init(app, secondary: true)])
        #expect(fixture.native.requests == [fixture.nativeCollapse])
        #expect(fixture.reveals == 0)
        #expect(fixture.leaves == 0)
    }

    // MARK: Temporary reveal

    @Test func unavailablePrimaryRevealsThenRecollapses() async throws {
        let fixture = try await RunnerFixture()
        fixture.results = [.unavailable, .finished]
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.presses == [.init(app), .init(app)])
        #expect(fixture.collapsedAtPress == [true, false])
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
        #expect(fixture.requestsAtReveal == [fixture.nativeCollapse], "willReveal must run before the expansion")
        #expect(fixture.reveals == 1)
        #expect(fixture.leaves == 0)
    }

    @Test("System items and the legacy spacer reveal before the first press", arguments: [26, 27])
    func systemAndLegacyItemsRevealFirst(major: Int) async throws {
        let fixture = try await RunnerFixture(major: major)
        #expect(try await fixture.run(major == 27 ? system : app) == .kept)
        #expect(fixture.collapsedAtPress == [false])
        #expect(fixture.reveals == 1)
        #expect(fixture.leaves == 0)
        if major == 27 {
            #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
            #expect(fixture.legacy.requests.isEmpty)
        } else {
            #expect(fixture.legacy.requests == [.collapse(.empty), .expand, .collapse(.empty)])
            #expect(fixture.native.requests.isEmpty)
        }
    }

    // MARK: Replacement

    enum Stage: CaseIterable {
        case directPress, expanding, popupClosed, popupUnconfirmed, preparingRecollapse, recollapsing
    }

    @Test("A replaced task stops without side effects", arguments: Stage.allCases)
    func supersededTaskHasNoSideEffects(stage: Stage) async throws {
        let fixture = try await RunnerFixture()
        // The replacement happens inside the suspended step. The old task isn't cancelled,
        // so only its token can stop it.
        let replace: @MainActor () -> Void = { fixture.replaceActivation() }
        var expected = [fixture.nativeCollapse, .expand]
        switch stage {
        case .directPress:
            // Unavailable would otherwise reveal the bar.
            fixture.results = [.unavailable]
            fixture.onPress = { _ in replace() }
            expected = [fixture.nativeCollapse]
        case .expanding:
            fixture.native.onExpand = replace
        case .popupClosed:
            fixture.onPress = { _ in replace() }
        case .popupUnconfirmed:
            fixture.results = [.unconfirmed]
            fixture.onPress = { _ in replace() }
        case .preparingRecollapse:
            fixture.coordinator.prepareInventory = { _ in
                replace()
                return []
            }
        case .recollapsing:
            // Too late to withdraw this request; the replacement expands again.
            fixture.native.onCollapse = replace
            expected.append(fixture.nativeCollapse)
        }

        #expect(try await fixture.run(stage == .directPress ? app : system) == nil)
        #expect(fixture.replacements == 1)
        #expect(fixture.leaves == 0)
        #expect(fixture.native.requests == expected)
        #expect(fixture.presses.count == (stage == .expanding ? 0 : 1))
        #expect(fixture.session.isActivating, "The replacement must stay active")
    }

    @Test("Switching icons while revealed collapses only once, after the second icon", .timeLimit(.minutes(1)))
    func switchingWhileRevealedStaysExpanded() async throws {
        let fixture = try await RunnerFixture()
        let (entered, signal) = AsyncStream<Void>.makeStream()
        let (popup, close) = AsyncStream<Void>.makeStream()
        var requestsAtSecondPress: [VisibilitySpy.Request] = []
        fixture.onPress = { [system] item in
            if item == system {
                signal.yield()
                // Ends when the task is cancelled.
                for await _ in popup {}
            } else {
                requestsAtSecondPress = fixture.native.requests
            }
        }
        let firstToken = try fixture.startActivation()
        let first = Task { await fixture.run(system, token: firstToken) }
        for await _ in entered { break }

        let secondToken = try fixture.startActivation()
        first.cancel()
        #expect(await fixture.run(other, token: secondToken) == .kept)
        #expect(await first.value == nil)

        let collapse = fixture.nativeCollapse
        #expect(requestsAtSecondPress.filter { $0 == collapse }.count == 1, "Only the initial collapse is allowed")
        #expect(fixture.native.requests.filter { $0 == collapse }.count == 2)
        #expect(fixture.native.requests.last == collapse)
        #expect(fixture.presses == [.init(system), .init(other)])
        #expect(fixture.leaves == 0)
        close.finish()
        signal.finish()
    }

    // MARK: Dismissal

    @Test("Closing the row before the press skips it and collapses again", arguments: [false, true])
    func dismissBeforePressSkipsPress(readerStarted: Bool) async throws {
        let fixture = try await RunnerFixture()
        if readerStarted {
            fixture.beforePress = { fixture.dismissRow() }
        } else {
            fixture.native.onExpand = { fixture.dismissRow() }
        }
        #expect(try await fixture.run(system) == .kept)
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
        #expect(fixture.leaves == 0)
    }

    @Test func dismissAfterPressStillRecollapses() async throws {
        let fixture = try await RunnerFixture()
        fixture.onPress = { _ in fixture.dismissRow() }
        #expect(try await fixture.run(system) == .kept)
        #expect(fixture.session.current == nil)
        #expect(fixture.presses == [.init(system)])
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
        #expect(fixture.leaves == 0)
    }

    // MARK: Leaving the bar expanded

    @Test func unconfirmedRevealLeavesExpanded() async throws {
        let fixture = try await RunnerFixture()
        fixture.results = [.unconfirmed]
        #expect(try await fixture.run(system) == .leftExpanded)
        #expect(fixture.leaves == 1)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand])
    }

    @Test func earlierPopupStillOpenLeavesExpanded() async throws {
        let fixture = try await RunnerFixture()
        fixture.previousPopupOpen = true
        #expect(try await fixture.run(system) == .leftExpanded)
        #expect(fixture.leaves == 1)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand])
    }

    @Test func failedRecollapseLeavesExpanded() async throws {
        let fixture = try await RunnerFixture()
        fixture.native.collapseError = .nativeOperationFailed
        #expect(try await fixture.run(system) == .leftExpanded)
        #expect(fixture.leaves == 1)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
        #expect(fixture.coordinator.appliedCollapse == false)
    }

    @Test func displayChangeAfterRevealLeavesExpanded() async throws {
        let fixture = try await RunnerFixture()
        fixture.native.onExpand = { fixture.display = 2 }
        #expect(try await fixture.run(system) == .leftExpanded)
        #expect(fixture.leaves == 1)
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand])
    }

    // MARK: Rebuilt menus

    @Test("A rebuilt menu forwards its choice without a press or a reveal", arguments: [26, 27])
    func rebuiltMenuForwardsChoice(major: Int) async throws {
        let fixture = try await RunnerFixture(major: major)
        fixture.useMenu(choosing: 3)
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.menuReads == [app])
        #expect(fixture.presented == [fixture.menu])
        #expect(fixture.picks == [3])
        #expect(fixture.presses.isEmpty)
        #expect(fixture.reveals == 0)
        #expect(fixture.leaves == 0)
        let backend = major == 27 ? fixture.native : fixture.legacy
        #expect(backend.requests.count == 1, "Only the fixture's own collapse is allowed")
    }

    @Test func closedRebuiltMenuPicksNothing() async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: nil)
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.presented.count == 1)
        #expect(fixture.picks.isEmpty)
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse])
    }

    @Test func failedPickNeverPressesStatusItem() async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: 3)
        fixture.pickSucceeds = false
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.picks == [3], "A pick is never retried")
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse])
    }

    @Test func unrepresentableMenuUsesOriginalPath() async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: 3)
        fixture.menu = nil
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.menuReads == [app])
        #expect(fixture.presented.isEmpty)
        #expect(fixture.presses == [.init(app)])
    }

    enum Unsupported: CaseIterable { case secondary, system, missingAnchor }

    @Test("Other clicks never read the menu", arguments: Unsupported.allCases)
    func otherClicksSkipRebuilding(reason: Unsupported) async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: 3)
        if reason == .missingAnchor { fixture.anchor = nil }
        #expect(try await fixture.run(reason == .system ? system : app, secondary: reason == .secondary) == .kept)
        #expect(fixture.menuReads.isEmpty)
        #expect(fixture.presented.isEmpty)
        #expect(fixture.presses.count == 1)
    }

    enum MenuStage: CaseIterable { case reading, presenting, picking }

    @Test("A click replaced around a rebuilt menu stops", arguments: MenuStage.allCases)
    func supersededMenuHasNoSideEffects(stage: MenuStage) async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: 3)
        fixture.onMenuStage = { if $0 == stage { fixture.replaceActivation() } }
        #expect(try await fixture.run(app) == nil)
        #expect(fixture.replacements == 1)
        #expect(fixture.presented.count == (stage == .reading ? 0 : 1))
        #expect(fixture.picks == (stage == .picking ? [3] : []))
        #expect(fixture.presses.isEmpty)
        #expect(fixture.leaves == 0)
        #expect(fixture.native.requests == [fixture.nativeCollapse])
    }

    @Test func displayChangeWhileReadingPresentsNothing() async throws {
        let fixture = try await RunnerFixture()
        fixture.useMenu(choosing: 3)
        fixture.onMenuStage = { if $0 == .reading { fixture.display = 2 } }
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.presented.isEmpty)
        #expect(fixture.picks.isEmpty)
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse])
    }

    @Test("A menu opened over an earlier click's reveal collapses the bar again")
    func rebuiltMenuOverRevealedBarRecollapses() async throws {
        let fixture = try await RunnerFixture()
        try await fixture.coordinator.temporary(false) { true }
        fixture.useMenu(choosing: 3)
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.picks == [3])
        #expect(fixture.presses.isEmpty)
        #expect(fixture.reveals == 0)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
    }

    @Test func rebuiltMenuNeverCollapsesOverEarlierPopup() async throws {
        let fixture = try await RunnerFixture()
        try await fixture.coordinator.temporary(false) { true }
        fixture.useMenu(choosing: 3)
        fixture.previousPopupOpen = true
        #expect(try await fixture.run(app) == .leftExpanded)
        #expect(fixture.leaves == 1)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand])
    }

    @Test("Closing the row over a revealed bar only collapses it again", arguments: [MenuStage.reading, .presenting])
    func dismissedMenuOverRevealedBarRecollapses(stage: MenuStage) async throws {
        let fixture = try await RunnerFixture()
        try await fixture.coordinator.temporary(false) { true }
        fixture.useMenu(choosing: 3)
        fixture.onMenuStage = { if $0 == stage { fixture.dismissRow() } }
        #expect(try await fixture.run(app) == .kept)
        #expect(fixture.presented.count == (stage == .reading ? 0 : 1))
        #expect(fixture.picks.isEmpty)
        #expect(fixture.presses.isEmpty)
        #expect(fixture.native.requests == [fixture.nativeCollapse, .expand, fixture.nativeCollapse])
    }
}

/// A collapsed menu bar with an open second row and a scripted AX client.
@MainActor
private final class RunnerFixture {
    struct Press: Equatable {
        let item: MenuBarRowItem
        let secondary: Bool

        init(_ item: MenuBarRowItem, secondary: Bool = false) {
            self.item = item
            self.secondary = secondary
        }
    }

    let native = VisibilitySpy()
    let legacy = VisibilitySpy()
    let session = MenuBarInteractionSession()
    let coordinator: MenuBarIconHidingCoordinator
    let tracker = MenuBarPopupTracker(owners: [42, 43, 44], menuBars: [], windows: { [] })
    private let presentation: UUID

    var display: UInt32? = 1
    var previousPopupOpen = false
    /// Results of successive presses; further presses finish normally.
    var results: [MenuBarRowAX.ActivationResult] = []
    var beforePress: (() -> Void)?
    var onPress: ((MenuBarRowItem) async -> Void)?
    private(set) var presses: [Press] = []
    private(set) var collapsedAtPress: [Bool?] = []
    private(set) var requestsAtReveal: [VisibilitySpy.Request] = []
    private(set) var reveals = 0
    private(set) var leaves = 0
    private(set) var replacements = 0
    var anchor: MenuBarPopupPlacement.Anchor?
    /// Nil when the menu can't be rebuilt.
    var menu: MenuBarMenuSnapshot?
    var choice: Int?
    var pickSucceeds = true
    /// Runs inside the suspended step.
    var onMenuStage: ((MenuBarActivationRunnerTests.MenuStage) -> Void)?
    private(set) var menuReads: [MenuBarRowItem] = []
    private(set) var presented: [MenuBarMenuSnapshot] = []
    private(set) var picks: [Int] = []

    var nativeCollapse: VisibilitySpy.Request { .collapse(native.visibleItems) }

    init(major: Int = 27) async throws {
        coordinator = MenuBarIconHidingCoordinator(
            operatingSystemMajorVersion: { major },
            nativeApplier: native,
            legacyApplier: legacy,
            visibleItemResolver: native
        )
        presentation = session.begin()
        try await coordinator.setCollapsed(true)
    }

    func useMenu(choosing choice: Int?) {
        let frame = CGRect(x: 600, y: 790, width: 36, height: 36)
        anchor = .init(icon: frame, row: frame, visible: CGRect(x: 0, y: 0, width: 1440, height: 875), primaryMaxY: 900)
        menu = MenuBarMenuSnapshot(id: UUID(), entries: [.init(id: 3, kind: .item, title: "Open")])
        self.choice = choice
    }

    func startActivation() throws -> UUID {
        try #require(session.startActivation(presentation))
    }

    func replaceActivation() {
        replacements += 1
        _ = session.startActivation(presentation)
    }

    /// What the controller does once a reveal has been requested.
    func dismissRow() {
        session.endPresentation()
        tracker.abandon()
    }

    func run(_ item: MenuBarRowItem, secondary: Bool = false) async throws -> MenuBarActivationRunner.Ending? {
        await run(item, secondary: secondary, token: try startActivation())
    }

    func run(
        _ item: MenuBarRowItem, secondary: Bool = false, token: UUID
    ) async -> MenuBarActivationRunner.Ending? {
        let runner = MenuBarActivationRunner(
            coordinator: coordinator,
            session: session,
            client: MenuBarRowAX(
                discover: { _, _, _ in [] },
                activate: { await self.press($0, secondary: false, context: $1) },
                showMenu: { await self.press($0, secondary: true, context: $1) },
                menu: { await self.readMenu($0) },
                pick: { await self.pick($0, $1, $2) }
            ),
            display: { self.display },
            willReveal: {
                self.reveals += 1
                self.requestsAtReveal = self.native.requests
            },
            leaveExpanded: { self.leaves += 1 },
            previousPopupOpen: { self.previousPopupOpen },
            presentMenu: { snapshot, _ in
                self.presented.append(snapshot)
                self.onMenuStage?(.presenting)
                return self.choice
            }
        )
        return await runner.run(
            item, secondary: secondary, token: token, context: .init(tracker: tracker, anchor: anchor)
        )
    }

    private func readMenu(_ item: MenuBarRowItem) -> MenuBarMenuSnapshot? {
        menuReads.append(item)
        onMenuStage?(.reading)
        return menu
    }

    private func pick(_ item: MenuBarRowItem, _ snapshot: MenuBarMenuSnapshot, _ id: Int) -> Bool {
        #expect(snapshot == menu)
        picks.append(id)
        onMenuStage?(.picking)
        return pickSucceeds
    }

    private func press(
        _ item: MenuBarRowItem, secondary: Bool, context: MenuBarActivationContext
    ) async -> MenuBarRowAX.ActivationResult {
        beforePress?()
        // The live reader has no better result for a refused press.
        guard context.tracker.beginPress() else { return .unconfirmed }
        presses.append(Press(item, secondary: secondary))
        collapsedAtPress.append(coordinator.appliedCollapse)
        let result = results.isEmpty ? .finished : results.removeFirst()
        await onPress?(item)
        return result
    }
}
