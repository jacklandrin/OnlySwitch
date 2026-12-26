import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// Scrolling for apps that offer it and then refuse.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActWheelTests {
    private typealias Engine = ScreenGuideActEngine<FakeAX>
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    private static let area = CGRect(x: 100, y: 100, width: 600, height: 400)
    private static let middle = CGPoint(x: 400, y: 300)

    private let ax = FakeAX()
    private let clock = JumpingClock(maximumSleeps: 5000)
    private let mouse: FakeMouse
    private let run = UUID()
    private let front = LockIsolated<Int32?>(42)
    private let isSecure = LockIsolated(false)
    private let owner = LockIsolated<@Sendable (CGPoint) -> pid_t?>({ _ in 42 })
    private let displays = LockIsolated([CGRect(x: 0, y: 0, width: 1920, height: 1080)])

    /// 1 is the window with a scroll area (2) that has a text (3) and a slider (4), and with a button below the window (5).
    init() {
        mouse = FakeMouse(clock: clock)
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.add(1, kAXWindowRole, "Page", in: 99, frame: Self.window)
        ax.add(2, "AXScrollArea", in: 1, frame: Self.area, actions: ["AXScrollUpByPage", "AXScrollDownByPage"])
        ax.add(3, kAXStaticTextRole, in: 2, frame: CGRect(x: 120, y: 280, width: 500, height: 40))
        ax.put(3, kAXValueAttribute, .text("Hello"))
        ax.add(4, kAXSliderRole, "Size", in: 2, frame: CGRect(x: 120, y: 340, width: 500, height: 20))
        ax.add(5, kAXButtonRole, "More", in: 1, frame: CGRect(x: 120, y: 900, width: 80, height: 20), actions: ["AXPress", "AXScrollToVisible"])
        ax.onPoint.setValue { _ in 3 }
        ax.react.setValue { _, _ in .attributeUnsupported }
    }

    private func engine() -> Engine {
        Engine(
            backend: ax, windows: { _ in [ScreenGuideWindows.Window(id: 7, frame: Self.window)] },
            environment: { [front, isSecure] in
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: front.value, bundleID: "com.example.web", ownBundleID: "own", isTrusted: true, isSecureInputOn: isSecure.value
                )
            },
            clock: clock,
            pointer: ScreenGuidePointerTools(pointing: mouse, owners: { [owner] in $0.map(owner.value) }, displays: { [displays] in displays.value })
        )
    }

    private func scroll(
        _ operation: ScreenGuideOperation = .page(up: false), before: (Engine) -> Void = { _ in }
    ) async throws -> ScreenGuideStepResult {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let element = try #require(seen.elements.first { operation == .reveal ? $0.facts.name == "More" : $0.facts.role == "AXScrollArea" })
        before(engine)
        return await engine.perform(
            run: run, step: ScreenGuideStep(generation: 1, elementID: element.id, operation: operation, facts: element.facts), pid: 42
        )
    }

    private func movesContents() {
        mouse.onPost { [ax] event, _ in
            guard case let .wheel(_, dy) = event else { return }
            ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 280 + CGFloat(dy))))
            ax.put(5, kAXPositionAttribute, .point(CGPoint(x: 120, y: 900 + CGFloat(dy))))
        }
    }

    @Test(arguments: [false, true]) func aRefusedPageIsScrolledWithTheWheel(up: Bool) async throws {
        movesContents()
        #expect(try await scroll(.page(up: up)) == .performed(.scrolled))
        #expect(mouse.turned == (up ? 320 : -320) && mouse.presses == 0)
        #expect(mouse.events.first == .move(Self.middle) && mouse.events.last == .move(FakeMouse.start))
        #expect(ax.calls.value == [up ? "AXScrollUpByPage 2" : "AXScrollDownByPage 2"])
    }

    /// Safari: nothing is asked of the app, which might claim to have done it.
    @Test func aWebPageThatOffersNoPagesIsScrolledWithTheWheel() async throws {
        ax.elements.withValue { $0[2]?.actions = ["AXScrollToVisible"] }
        ax.react.setValue { _, _ in .success }
        movesContents()
        #expect(try await scroll() == .performed(.scrolled))
        #expect(mouse.turned == -320 && ax.calls.value.isEmpty)
    }

    @Test(arguments: [AXError.success, .cannotComplete, .failure]) func theWheelIsOnlyForARefusal(answer: AXError) async throws {
        ax.react.setValue { _, _ in answer }
        _ = try await scroll()
        #expect(mouse.events.isEmpty)
    }

    /// A text that changes by itself, such as a clock, proves nothing.
    @Test func whatDoesNotMoveIsSaid() async throws {
        mouse.onPost { [ax] _, count in ax.put(3, kAXValueAttribute, .text("\(count)")) }
        #expect(try await scroll() == .performed(.notMoved))
        #expect(mouse.turned == -320)
    }

    @Test func theWheelTurnsOverNoValueAndOnlyInsideTheArea() async throws {
        movesContents()
        ax.onPoint.setValue { $0 == Self.middle ? 4 : 3 }
        #expect(try await scroll() == .performed(.scrolled))
        #expect(mouse.events.first == .move(CGPoint(x: 400, y: 220)))
        for node in [4, 5, nil] {
            let test = Self()
            test.ax.onPoint.setValue { _ in node }
            #expect(try await test.scroll() == .performed(.failed))
            #expect(test.mouse.events.isEmpty)
        }
    }

    /// A button that shows under the pointer, or something that goes the other way.
    @Test func otherChangesAreNoScrolling() async throws {
        mouse.onPost { [ax] _, count in
            if count == 1 { ax.add(6, kAXButtonRole, "Copy", in: 2, frame: CGRect(x: 600, y: 120, width: 40, height: 20), actions: ["AXPress"]) }
        }
        #expect(try await scroll() == .performed(.unconfirmed))
        let test = Self()
        test.mouse.onPost { [ax = test.ax] event, _ in if case .wheel = event { ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 300))) } }
        #expect(try await test.scroll() == .performed(.unconfirmed))
    }

    /// The end of a list gives way and springs back.
    @Test func whatSpringsBackHasNotScrolled() async throws {
        let isTurned = LockIsolated(false)
        mouse.onPost { [ax] event, _ in
            if case .wheel = event { isTurned.setValue(true); ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 240))) }
        }
        // The first reading sees it moved, the next one back in its place.
        let readings = LockIsolated(0)
        ax.onRead.setValue { [ax] node, attributes in
            guard node == 3, isTurned.value, attributes.contains(kAXPositionAttribute) else { return }
            readings.withValue { $0 += 1 }
            if readings.value == 2 { ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 280))) }
        }
        #expect(try await scroll() == .performed(.notMoved))
        #expect(readings.value > 2)
    }

    @Test func aListThatReusesItsRowsHasScrolled() async throws {
        for row in 0..<6 {
            ax.add(20 + row, kAXStaticTextRole, in: 2, frame: CGRect(x: 120, y: 110 + row * 25, width: 300, height: 20))
            ax.put(20 + row, kAXValueAttribute, .text("Row \(row)"))
        }
        mouse.onPost { [ax] event, _ in
            if case .wheel = event { for row in 0..<6 { ax.put(20 + row, kAXValueAttribute, .text("Row \(row + 6)")) } }
        }
        #expect(try await scroll() == .performed(.scrolled))
    }

    /// The contents bring the slider under the pointer.
    @Test func theWheelStopsBeforeAValue() async throws {
        mouse.onPost { [ax, mouse] event, _ in
            guard case .wheel = event else { return }
            ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 280 + CGFloat(mouse.turned))))
            if mouse.turned <= -80 { ax.onPoint.setValue { _ in 4 } }
        }
        #expect(try await scroll() == .performed(.scrolled))
        #expect(mouse.turned == -80 && mouse.events.last == .move(FakeMouse.start))
    }

    @Test func aListInsideIsAvoidedWherePossible() async throws {
        movesContents()
        ax.add(6, "AXScrollArea", in: 2, frame: CGRect(x: 120, y: 250, width: 500, height: 100), actions: ["AXScrollDownByPage"])
        ax.add(7, kAXStaticTextRole, in: 6)
        ax.onPoint.setValue { $0 == Self.middle ? 7 : 3 }
        #expect(try await scroll() == .performed(.scrolled))
        #expect(mouse.events.first == .move(CGPoint(x: 400, y: 220)))
    }

    /// The window is no longer what it was, so it is looked at again.
    @Test func afterAnotherStepTheWheelWaitsForANewLook() async throws {
        ax.add(6, kAXTextFieldRole, "Find", in: 1, settable: [kAXValueAttribute])
        ax.put(6, kAXValueAttribute, .text(""))
        ax.react.setValue { ax, call in
            guard call.hasPrefix(kAXValueAttribute) else { return .attributeUnsupported }
            ax.put(6, kAXValueAttribute, .text("a"))
            return .success
        }
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let field = try #require(seen.elements.first { $0.facts.name == "Find" }), area = try #require(seen.elements.first { $0.facts.role == "AXScrollArea" })
        let type = ScreenGuideStep(generation: 1, elementID: field.id, operation: .replaceText("a"), facts: field.facts)
        #expect(await engine.perform(run: run, step: type, pid: 42) == .performed(.textMatches))
        let page = ScreenGuideStep(generation: 1, index: 1, elementID: area.id, operation: .page(up: false), facts: area.facts)
        #expect(await engine.perform(run: run, step: page, pid: 42) == .stale)
        #expect(mouse.events.isEmpty)
    }

    @Test func onlyThePartThatCanBeSeenCounts() async throws {
        movesContents()
        ax.put(2, kAXSizeAttribute, .size(CGSize(width: 600, height: 9000)))
        #expect(try await scroll() == .performed(.scrolled))
        #expect(mouse.events.first == .move(CGPoint(x: 400, y: 350)))
    }

    @Test func whatIsBelowTheWindowComesNearer() async throws {
        movesContents()
        #expect(try await scroll(.reveal) == .performed(.scrolled))
        #expect(mouse.turned < -400 && mouse.turned > -500)
        #expect(mouse.events.first == .move(CGPoint(x: 160, y: 300)))
        // Another part of the window went by.
        let wrong = Self()
        wrong.mouse.onPost { [ax = wrong.ax] event, _ in if case .wheel = event { ax.put(3, kAXPositionAttribute, .point(CGPoint(x: 120, y: 200))) } }
        #expect(try await wrong.scroll(.reveal) == .performed(.unconfirmed))
        // Where the wheel could change nothing about it.
        let visible = Self()
        visible.ax.put(5, kAXPositionAttribute, .point(CGPoint(x: 120, y: 200)))
        #expect(try await visible.scroll(.reveal) == .performed(.notMoved) && visible.mouse.events.isEmpty)
    }

    @Test func nothingTurnsElsewhere() async throws {
        let changes: [(ScreenGuideStepResult, (Self) -> Void)] = [
            (.performed(.failed), { $0.owner.setValue { _ in 77 } }), (.performed(.failed), { $0.displays.setValue([]) }),
            (.userTookOver, { $0.mouse.handMoves(from: .zero, x: 0.1) }), (.userTookOver, { $0.mouse.press() }),
        ]
        for (expected, change) in changes {
            let test = Self()
            #expect(try await test.scroll { _ in change(test) } == expected)
            #expect(test.mouse.events.isEmpty)
        }
        for change in [{ $0.front.setValue(1) }, { $0.isSecure.setValue(true) }] as [(Self) -> Void] {
            let test = Self()
            // Only once the pointer is there.
            test.mouse.onPost { event, _ in if case .move = event { change(test) } }
            guard case .refused = try await test.scroll() else { Issue.record("Not refused"); return }
            #expect(test.mouse.turned == 0)
        }
    }

    @Test func aStopOrAHandEndsItOnTheWay() async throws {
        let engine = LockIsolated<Engine?>(nil)
        mouse.onPost { [run] _, count in if count == 4 { engine.value?.stop(run) } }
        _ = try await scroll { engine.setValue($0) }
        #expect(mouse.events.count == 4)
        let test = Self()
        test.mouse.onPost { [mouse = test.mouse, clock = test.clock] _, count in if count == 3 { mouse.handMoves(from: clock.elapsed, x: 5) } }
        #expect(try await test.scroll() == .userTookOver)
        #expect(abs(test.mouse.turned) < 320)
    }
}
