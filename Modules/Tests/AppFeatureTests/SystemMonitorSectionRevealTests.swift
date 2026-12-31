import AppKit
import ComposableArchitecture
import Extensions
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct SystemMonitorSectionRevealTests {
    @Test func clickOpensAHiddenListOnTheSystemMonitor() throws {
        let click = try Click(shown: false, selected: .controls)
        click.perform()
        #expect(click.popover.showCount == 1)
        #expect(click.popover.closeCount == 0)
        #expect(click.revealStore.pending == .init(section: .systemMonitor, host: .popover))
    }

    @Test func clickReopensAHiddenListThatWasLastOnTheSystemMonitor() throws {
        let click = try Click(shown: false, selected: .systemMonitor)
        click.perform()
        #expect(click.popover.showCount == 1)
        #expect(click.popover.closeCount == 0)
    }

    @Test func clickSwitchesAnOpenListWithoutClosingIt() throws {
        let click = try Click(shown: true, selected: .screenshots)
        click.perform()
        #expect(click.popover.showCount == 0)
        #expect(click.popover.closeCount == 0)
        #expect(click.revealStore.pending == .init(section: .systemMonitor, host: .popover))
    }

    @Test func clickClosesAListThatAlreadyShowsTheSystemMonitor() throws {
        let click = try Click(shown: true, selected: .systemMonitor)
        click.perform()
        #expect(click.popover.closeCount == 1)
        #expect(click.revealStore.pending == nil)
    }

    @Test(arguments: [false, true])
    func clickOnlyTogglesTheListWhileTheTabIsHidden(shown: Bool) throws {
        let click = try Click(shown: shown, selected: .controls, tabVisible: false)
        click.perform()
        #expect(click.popover.showCount == (shown ? 0 : 1))
        #expect(click.popover.closeCount == (shown ? 1 : 0))
        #expect(click.revealStore.pending == nil)
    }

    @Test func aLaterRequestReplacesAnUnconsumedOne() async {
        let store = TestStore(initialState: SectionRevealFeature.State()) { SectionRevealFeature() }
        await store.send(.request(.screenshots, in: .popover)) {
            $0.pending = .init(section: .screenshots, host: .popover)
        }
        await store.send(.request(.systemMonitor, in: .popover)) {
            $0.pending = .init(section: .systemMonitor, host: .popover)
        }
        await store.send(.consumed(.popover)) { $0.pending = nil }
    }
}

@MainActor
private struct Click {
    let popover: PopoverSpy
    let revealStore = Store(initialState: SectionRevealFeature.State()) { SectionRevealFeature() }
    private let controller: StatusBarController
    private let defaults: UserDefaults
    private let suite = "SystemMonitorSectionRevealTests.\(UUID().uuidString)"

    init(shown: Bool, selected: SectionBar.Section, tabVisible: Bool? = nil) throws {
        popover = PopoverSpy(isShown: shown)
        defaults = try #require(UserDefaults(suiteName: suite))
        if let tabVisible { defaults.set(tabVisible, forKey: UserDefaults.Key.showSystemMonitorTab) }
        controller = StatusBarController(popover, appearance: { .single }, configuresSystemIntegrations: false)
        controller.listSelectedSection = selected
    }

    func perform() {
        controller.toggleSystemMonitorSection(defaults: defaults, revealStore: revealStore)
        defaults.removePersistentDomain(forName: suite)
    }
}

private final class PopoverSpy: NSPopover {
    private var presented: Bool
    private(set) var showCount = 0
    private(set) var closeCount = 0

    init(isShown: Bool) {
        presented = isShown
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isShown: Bool { presented }

    override func show(relativeTo positioningRect: NSRect, of positioningView: NSView, preferredEdge: NSRectEdge) {
        showCount += 1
        presented = true
    }

    override func performClose(_ sender: Any?) {
        closeCount += 1
        presented = false
    }
}
