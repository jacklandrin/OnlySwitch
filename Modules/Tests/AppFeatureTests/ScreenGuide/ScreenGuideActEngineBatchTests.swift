import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// Several steps for one observation. Each control is good for one attempt, and any doubt ends them all.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActEngineBatchTests {
    private let ax = FakeAX()
    private let run = UUID()
    private let front = LockIsolated<Int32?>(42)
    private let isSecure = LockIsolated(false)
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)

    /// 1 is the window with three buttons (2, 3, 4) and a text field (5).
    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.put(0, kAXMenuBarAttribute, .node(10))
        ax.add(1, kAXWindowRole, "Untitled", in: 99, frame: Self.window)
        ax.add(2, kAXButtonRole, "One", in: 1, actions: ["AXPress"])
        ax.add(3, kAXButtonRole, "Two", in: 1, actions: ["AXPress"])
        ax.add(4, kAXButtonRole, "Three", in: 1, actions: ["AXPress"])
        ax.add(5, kAXTextFieldRole, "Title", in: 1, settable: [kAXValueAttribute, kAXFocusedAttribute])
        ax.put(5, kAXValueAttribute, .text(""))
        ax.add(10, kAXMenuBarRole, in: 99)
        ax.add(11, kAXMenuBarItemRole, "Apple", in: 10)
        ax.add(12, kAXMenuBarItemRole, "File", in: 10)
        ax.add(13, kAXMenuRole, in: 12)
        ax.add(14, kAXMenuItemRole, "Export…", in: 13, actions: ["AXPress"])
    }

    private func engine() -> ScreenGuideActEngine<FakeAX> {
        ScreenGuideActEngine(
            backend: ax, windows: { _ in [ScreenGuideWindows.Window(id: 7, frame: Self.window)] },
            environment: { [front, isSecure] in
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: front.value, bundleID: "com.apple.TextEdit", ownBundleID: "own", isTrusted: true,
                    isSecureInputOn: isSecure.value
                )
            },
            clock: ImmediateClock()
        )
    }

    private func step(
        _ index: Int, _ name: String, _ operation: ScreenGuideOperation = .press, in observation: ScreenGuideObservation
    ) throws -> ScreenGuideStep {
        let element = try #require(observation.elements.first { $0.facts.name == name })
        return ScreenGuideStep(generation: 1, index: index, elementID: element.id, operation: operation, facts: element.facts)
    }

    /// Two steps, with something happening in between, then a third after everything was put right again.
    private func perform(
        _ first: (name: String, operation: ScreenGuideOperation) = ("One", .press), then name: String = "Two",
        between: (ScreenGuideActEngine<FakeAX>) -> Void = { _ in }, afterwards: () -> Void = {}
    ) async throws -> [ScreenGuideStepResult] {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        var results = [await engine.perform(run: run, step: try step(0, first.name, first.operation, in: seen), pid: 42)]
        between(engine)
        results.append(await engine.perform(run: run, step: try step(1, name, in: seen), pid: 42))
        afterwards()
        results.append(await engine.perform(run: run, step: try step(2, "Three", in: seen), pid: 42))
        return results
    }

    @Test func differentControlsOfOneObservationCanBeUsedInTurn() async throws {
        #expect(try await perform() == Array(repeating: .performed(.unconfirmed), count: 3))
        #expect(ax.calls.value == ["AXPress 2", "AXPress 3", "AXPress 4"])
    }

    /// If a calculator's window counts as a dialog, its display is what the dialog says. Risky words there still count.
    @Test(arguments: ["12", "Delete 3 notes?"]) func theDisplayMayChangeBetweenKeys(display: String) async throws {
        ax.put(1, kAXSubroleAttribute, .text(kAXDialogSubrole))
        ax.add(6, kAXStaticTextRole, in: 1)
        ax.put(6, kAXValueAttribute, .text("0"))
        let results = try await perform(between: { _ in ax.put(6, kAXValueAttribute, .text(display)) })
        #expect(results.dropFirst().first == (display == "12" ? .performed(.unconfirmed) : .stale))
        #expect(ax.calls.value.count == (display == "12" ? 3 : 1))
    }

    /// The first step was judged by the user or a preview, so everything has to be as it was then.
    @Test func beforeTheFirstPressADialogMustNotChange() async throws {
        ax.put(1, kAXSubroleAttribute, .text(kAXDialogSubrole))
        ax.add(6, kAXStaticTextRole, in: 1)
        ax.put(6, kAXValueAttribute, .text("0"))
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        #expect(seen.elements.first { $0.facts.name == "One" }?.facts.dialogTexts.contains("0") == true)
        ax.put(6, kAXValueAttribute, .text("1"))
        #expect(await engine.perform(run: run, step: try step(0, "One", in: seen), pid: 42) == .stale)
        #expect(ax.calls.value.isEmpty)
    }

    /// And after a doubt about one step there is no other.
    @Test func theSameControlCannotBeUsedTwice() async throws {
        #expect(try await perform(then: "One") == [.performed(.unconfirmed), .stale, .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    /// The entry is used up before anything is waited for.
    @Test func twoCallsForTheSameStepPressOnce() async throws {
        let engine = engine()
        let step = try step(0, "One", in: try await engine.observe(run: run, generation: 1, pid: 42))
        async let first = engine.perform(run: run, step: step, pid: 42)
        async let second = engine.perform(run: run, step: step, pid: 42)
        let results = await [first, second]
        #expect(results.count { $0 == .stale } == 1)
        #expect(ax.calls.value == ["AXPress 2"])
    }

    // MARK: Between two steps

    @Test func aSheetPreventsTheSecond() async throws {
        let results = try await perform(between: { _ in ax.add(6, kAXSheetRole, in: 1) }, afterwards: {
            ax.put(1, kAXChildrenAttribute, .nodes([2, 3, 4, 5]))
        })
        #expect(results == [.performed(.unconfirmed), .stale, .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func aChangedControlPreventsTheSecond() async throws {
        let changes: [(FakeAX) -> Void] = [
            { $0.put(3, kAXTitleAttribute, .text("Delete")) }, { $0.put(3, kAXEnabledAttribute, .flag(false)) },
            { $0.put(3, kAXPositionAttribute, .point(CGPoint(x: 200, y: 20))) }, { $0.elements.withValue { $0[3] = nil } },
            { $0.elements.withValue { $0[3]?.pid = 43 } }, { $0.silent.setValue([3]) },
        ]
        for change in changes {
            let test = Self()
            #expect(try await test.perform(between: { _ in change(test.ax) }) == [.performed(.unconfirmed), .stale, .stale])
            #expect(test.ax.calls.value == ["AXPress 2"])
        }
    }

    /// The first step itself can be what changes the second control.
    @Test func aControlThatTheFirstStepChangedIsNotUsed() async throws {
        ax.react.setValue { ax, _ in ax.put(3, kAXTitleAttribute, .text("Delete")); return .success }
        #expect(try await perform() == [.performed(.unconfirmed), .stale, .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func anotherAppInFrontPreventsTheSecond() async throws {
        let results = try await perform(between: { _ in front.setValue(1) }, afterwards: { front.setValue(42) })
        #expect(results == [.performed(.unconfirmed), .refused(.leftApp), .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func secureInputPreventsTheSecond() async throws {
        let results = try await perform(between: { _ in isSecure.setValue(true) }, afterwards: { isSecure.setValue(false) })
        #expect(results == [.performed(.unconfirmed), .refused(.secureInput), .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func aStopPreventsTheSecond() async throws {
        #expect(try await perform(between: { $0.stop(run) }) == [.performed(.unconfirmed), .skipped, .skipped])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func aStopDuringTheFirstPreventsTheSecond() async throws {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        ax.react.setValue { [run] _, _ in engine.stop(run); return .success }
        #expect(await engine.perform(run: run, step: try step(0, "One", in: seen), pid: 42) == .performed(.unconfirmed))
        #expect(await engine.perform(run: run, step: try step(1, "Two", in: seen), pid: 42) == .skipped)
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func aStepThatIsHandedOverEndsTheObservation() async throws {
        ax.put(3, kAXTitleAttribute, .text("Delete Permanently"))
        #expect(try await perform(then: "Delete Permanently") == [.performed(.unconfirmed), .handOver(.deletes), .stale])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    // MARK: After the first step

    /// Nothing that was read before can still be trusted.
    @Test(arguments: ["window", "gone", "failed", "unanswered", "unanswered change", "focus", "menu"])
    func aResultThatDoesNotGoOnForgetsTheRest(reason: String) async throws {
        var first: (name: String, operation: ScreenGuideOperation) = ("One", .press)
        let expected: ScreenGuideStepResult
        switch reason {
        case "window":
            ax.react.setValue { ax, _ in ax.add(6, kAXSheetRole, in: 1); return .success }
            expected = .performed(.windowChanged)
        case "gone":
            ax.react.setValue { ax, _ in ax.elements.withValue { $0[2] = nil }; return .success }
            expected = .performed(.gone)
        case "failed":
            ax.react.setValue { _, _ in .actionUnsupported }
            expected = .performed(.failed)
        case "unanswered":
            ax.react.setValue { _, _ in .cannotComplete }
            expected = .unanswered(.unconfirmed)
        case "unanswered change":
            ax.react.setValue { ax, _ in ax.put(2, kAXTitleAttribute, .text("Newer")); return .cannotComplete }
            expected = .unanswered(.changed)
        case "focus":
            first = ("Title", .focus)
            expected = .performed(.unconfirmed)
        default:
            first = ("Export…", .choose)
            expected = .performed(.unconfirmed)
        }
        // The sheet closes again, so only the engine's memory can prevent the next step.
        let results = try await perform(first, between: { _ in ax.put(1, kAXChildrenAttribute, .nodes([2, 3, 4, 5])) })
        #expect(results == [expected, .stale, .stale])
        #expect(ax.calls.value.count == 1)
    }

    @Test(arguments: ["text", "focus", "changed"])
    func aCertainResultGoesOn(reason: String) async throws {
        var first: (name: String, operation: ScreenGuideOperation) = ("Title", .replaceText("Hi"))
        let expected: ScreenGuideStepResult
        switch reason {
        case "text":
            ax.react.setValue { ax, _ in ax.put(5, kAXValueAttribute, .text("Hi")); return .success }
            expected = .performed(.textMatches)
        case "focus":
            first = ("Title", .focus)
            ax.react.setValue { ax, _ in ax.put(5, kAXFocusedAttribute, .flag(true)); return .success }
            expected = .performed(.focused)
        default:
            first = ("One", .press)
            ax.react.setValue { ax, _ in ax.put(2, kAXTitleAttribute, .text("Newer")); return .success }
            expected = .performed(.changed)
        }
        // From the second step on, the presses change nothing.
        let results = try await perform(first, between: { _ in ax.react.setValue { _, _ in .success } })
        #expect(results == [expected, .performed(.unconfirmed), .performed(.unconfirmed)])
        #expect(ax.calls.value.count == 3)
    }

    @Test(arguments: [AXError.cannotComplete, .failure])
    func onlyAnErrorThatMayHaveWorkedIsUnanswered(error: AXError) async throws {
        ax.react.setValue { _, _ in error }
        #expect(try await perform().first == .unanswered(.unconfirmed))
        #expect(ax.calls.value == ["AXPress 2"])
    }

    // MARK: Web pages

    @Test func aWebPageIsNoticed() async throws {
        #expect(try await engine().observe(run: run, generation: 1, pid: 42).hasWebArea == false)
        ax.add(6, kAXGroupRole, in: 1)
        ax.add(7, "AXWebArea", in: 6)
        #expect(try await engine().observe(run: run, generation: 1, pid: 42).hasWebArea)
    }
}
