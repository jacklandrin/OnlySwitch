import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// Menus and popovers of controls: what is read of them, and how an item is used after the click on Confirm closed them.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActMenuTests {
    private let ax = FakeAX()
    private let run = UUID()
    private let front = LockIsolated<Int32?>(42)
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)

    /// 1 is the window with a toolbar (2) and the Share button (3) in it. Its menu (4) has two items (5, 6).
    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.add(1, kAXWindowRole, "Photos", in: 99, frame: Self.window)
        ax.add(2, kAXToolbarRole, in: 1)
        ax.add(3, kAXButtonRole, "Share", in: 2, actions: ["AXPress"])
        Self.open(ax)
    }

    private static func open(_ ax: FakeAX, _ role: String = kAXMenuRole, _ first: Int = 4, items: [String] = ["Mail", "Set Wallpaper"]) {
        ax.put(3, kAXChildrenAttribute, .nodes([]))
        ax.add(first, role, in: 3)
        for (index, item) in items.enumerated() {
            ax.add(first + 1 + index, role == kAXMenuRole ? kAXMenuItemRole : kAXButtonRole, item, in: first, actions: ["AXPress"])
        }
    }
    private static func close(_ ax: FakeAX) {
        ax.put(3, kAXChildrenAttribute, .nodes([]))
        ax.elements.withValue { elements in for node in 4...6 { elements[node] = nil } }
    }

    private func engine() -> ScreenGuideActEngine<FakeAX> {
        ScreenGuideActEngine(
            backend: ax, windows: { _ in [ScreenGuideWindows.Window(id: 7, frame: Self.window)] },
            environment: { [front] in
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: front.value, bundleID: "com.apple.Photos", ownBundleID: "own", isTrusted: true, isSecureInputOn: false
                )
            },
            clock: ImmediateClock()
        )
    }

    private func press(
        _ name: String, confirmed: Set<ScreenGuideActWarning>, before: (ScreenGuideActEngine<FakeAX>) -> Void = { _ in }
    ) async throws -> ScreenGuideStepResult {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let element = try #require(seen.elements.first { $0.facts.name == name })
        var step = ScreenGuideStep(generation: 1, elementID: element.id, operation: element.facts.isMenuItem ? .choose : .press, facts: element.facts)
        step.confirmed = confirmed
        before(engine)
        return await engine.perform(run: run, step: step, pid: 42)
    }

    @Test(arguments: [kAXMenuRole, kAXPopoverRole])
    func whatIsInItKnowsWhatOpenedIt(role: String) async throws {
        Self.open(ax, role)
        let seen = try await engine().observe(run: run, generation: 1, pid: 42).elements.map(\.facts)
        #expect(try #require(seen.first { $0.name == "Share" }).isInToolbar)
        #expect(try #require(seen.first { $0.name == "Mail" }).openers == ["Share"])
        #expect(try #require(seen.first { $0.name == "Share" }).openers.isEmpty)
    }

    @Test func aToolbarOfAWebPageIsNone() async throws {
        ax.add(8, "AXWebArea", in: 1)
        ax.add(9, kAXToolbarRole, in: 8)
        ax.add(10, kAXButtonRole, "分享", in: 9, actions: ["AXPress"])
        let seen = try await engine().observe(run: run, generation: 1, pid: 42).elements
        #expect(try #require(seen.first { $0.facts.name == "分享" }).facts.isInToolbar == false)
    }

    @Test func theShareButtonIsPressedWithoutAYesAndItsItemsAreNot() async throws {
        #expect(try await press("Share", confirmed: []) == .performed(.unconfirmed))
        #expect(ax.calls.value == ["AXPress 3"])
        #expect(try await press("Mail", confirmed: []) == .stale)
        #expect(try await press("Set Wallpaper", confirmed: [.sends]) == .stale)
        #expect(ax.calls.value == ["AXPress 3"])
        #expect(try await press("Set Wallpaper", confirmed: [.changesWallpaper]) == .performed(.unconfirmed))
        #expect(ax.calls.value == ["AXPress 3", "AXPress 6"])
    }

    /// The click on Confirm closes the menu. The new one has other elements.
    @Test func aClosedMenuIsOpenedOnceMore() async throws {
        ax.react.setValue { ax, call in
            if call == "AXPress 3" { Self.open(ax, kAXMenuRole, 24) }
            return .success
        }
        let result = try await press("Set Wallpaper", confirmed: [.changesWallpaper]) { _ in Self.close(ax) }
        #expect(result == .performed(.unconfirmed), "\(result)")
        #expect(ax.calls.value == ["AXPress 3", "AXPress 26"])
    }

    @Test(arguments: [["Mail"], ["Mail", "Set Wallpaper", "Set Wallpaper"], ["Mail", "Set Wallpaper Everywhere"]])
    func onlyExactlyTheSameItemIsUsed(items: [String]) async throws {
        ax.react.setValue { ax, call in
            if call == "AXPress 3" { Self.open(ax, kAXMenuRole, 24, items: items) }
            return .success
        }
        #expect(try await press("Set Wallpaper", confirmed: [.changesWallpaper]) { _ in Self.close(ax) } == .handOver(.opensMenu))
        #expect(ax.calls.value == ["AXPress 3"])
    }

    @Test func aMenuThatStaysClosedIsPressedOnlyOnce() async throws {
        #expect(try await press("Mail", confirmed: [.sends]) { _ in Self.close(ax) } == .handOver(.opensMenu))
        #expect(ax.calls.value == ["AXPress 3"])
    }

    @Test func nothingIsOpenedAgainAfterAStopOrInAnotherApp() async throws {
        #expect(try await press("Mail", confirmed: [.sends]) { engine in Self.close(ax); engine.stop(run) } == .skipped)
        #expect(ax.calls.value.isEmpty)
        Self.open(ax)
        #expect(try await press("Mail", confirmed: [.sends]) { _ in Self.close(ax); front.setValue(1) } != .performed(.unconfirmed))
        #expect(ax.calls.value.isEmpty)
    }

    @Test func aStopDuringTheLastReadsOpensNothing() async throws {
        let result = try await press("Mail", confirmed: [.sends]) { engine in
            Self.close(ax)
            ax.onRead.setValue { node, attributes in if node == 3, attributes == [kAXTitleUIElementAttribute] { engine.stop(run) } }
            ax.put(3, kAXTitleAttribute, .text(""))
        }
        #expect(result != .performed(.unconfirmed) && ax.calls.value.isEmpty)
    }

    /// Its name comes from a text beside it, or it has none.
    @Test(arguments: [true, false]) func anOpenerWithoutATitleOfItsOwn(hasLabel: Bool) async throws {
        ax.put(3, kAXTitleAttribute, .text(""))
        if hasLabel {
            ax.add(9, kAXStaticTextRole, in: 1)
            ax.put(9, kAXValueAttribute, .text("Send to"))
            ax.put(3, kAXTitleUIElementAttribute, .node(9))
        }
        let mail = try await engine().observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.name == "Mail" }
        #expect(try #require(mail).facts.openers == [hasLabel ? "Send to" : ""])
        ax.react.setValue { ax, call in
            if call == "AXPress 3" { Self.open(ax, kAXMenuRole, 24) }
            return .success
        }
        let result = try await press("Mail", confirmed: hasLabel ? [.sends] : [.risky]) { _ in Self.close(ax) }
        // "Send to" would have to be confirmed itself.
        #expect(result == (hasLabel ? .handOver(.opensMenu) : .performed(.unconfirmed)), "\(result)")
        #expect(ax.calls.value == (hasLabel ? [] : ["AXPress 3", "AXPress 25"]))
    }

    @Test func aMenuThatBelongsToNoButtonIsUnknown() async throws {
        ax.add(30, kAXMenuRole, in: 1)
        ax.add(31, kAXMenuItemRole, "Messages", in: 30, actions: ["AXPress"])
        let seen = try await engine().observe(run: run, generation: 1, pid: 42).elements
        #expect(try #require(seen.first { $0.facts.name == "Messages" }).facts.openers == [""])
        #expect(try await press("Messages", confirmed: []) == .stale)
        #expect(ax.calls.value.isEmpty)
    }

    @Test func anItemInANamedListOfAPopoverIsFoundAgain() async throws {
        func fill(_ first: Int) {
            ax.put(3, kAXChildrenAttribute, .nodes([]))
            ax.add(first, kAXPopoverRole, in: 3)
            ax.add(first + 1, kAXListRole, "People", in: first)
            ax.add(first + 2, kAXButtonRole, "小明", in: first + 1, actions: ["AXPress"])
        }
        fill(40)
        ax.react.setValue { ax, call in if call == "AXPress 3" { fill(50) }; return .success }
        let result = try await press("小明", confirmed: [.sends]) { _ in
            ax.put(3, kAXChildrenAttribute, .nodes([]))
            ax.elements.withValue { elements in for node in 40...42 { elements[node] = nil } }
        }
        #expect(result == .performed(.unconfirmed), "\(result)")
        #expect(ax.calls.value == ["AXPress 3", "AXPress 52"])
    }

    @Test func aMenuWithinAMenuIsLeftToTheUser() async throws {
        ax.add(7, kAXMenuRole, in: 5)
        ax.add(8, kAXMenuItemRole, "小明", in: 7, actions: ["AXPress"])
        let result = try await press("小明", confirmed: [.sends]) { _ in
            ax.put(5, kAXChildrenAttribute, .nodes([]))
            ax.elements.withValue { $0[7] = nil; $0[8] = nil }
        }
        #expect(result == .handOver(.opensMenu) && ax.calls.value.isEmpty, "\(result)")
    }

    @Test(arguments: [10, 40, 80]) func aToolbarDeepInAWebPageIsNone(depth: Int) async throws {
        ax.add(100, "AXWebArea", in: 1)
        for level in 1...depth { ax.add(100 + level, kAXGroupRole, in: 99 + level) }
        ax.add(300, kAXToolbarRole, in: 100 + depth)
        ax.add(301, kAXButtonRole, "分享", in: 300, actions: ["AXPress"])
        let seen = try await engine().observe(run: run, generation: 1, pid: 42).elements
        #expect(try #require(seen.first { $0.facts.name == "分享" }).facts.isInToolbar == false)
    }

    /// The button is now one that does something itself.
    @Test func anOpenerThatChangedIsNotPressed() async throws {
        let result = try await press("Mail", confirmed: [.sends]) { _ in
            Self.close(ax)
            ax.put(3, kAXTitleAttribute, .text("Send"))
        }
        #expect(result != .performed(.unconfirmed) && ax.calls.value.isEmpty)
    }
}
