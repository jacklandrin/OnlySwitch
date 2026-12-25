import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// Clicking and drawing through the engine, with a made-up app and a made-up pointer.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuidePointerEngineTests {
    private typealias Engine = ScreenGuideActEngine<FakeAX>
    private static let window = CGRect(x: 100, y: 50, width: 1000, height: 500)
    /// 600|300, 700|300.
    private static let place = ScreenGuidePoint(x: 500, y: 500)
    private static let click = ScreenGuideOperation.click(place, count: 1)
    private static let draw = ScreenGuideOperation.draw([[place, .init(x: 600, y: 500)]])
    private static let strokes = ScreenGuideOperation.draw([[place, .init(x: 600, y: 500)], [.init(x: 200, y: 200), .init(x: 300, y: 200)]])

    private let ax = FakeAX()
    private let clock = JumpingClock(maximumSleeps: 5000)
    private let mouse: FakeMouse
    private let run = UUID()
    private let front = LockIsolated<Int32?>(42)
    private let isSecure = LockIsolated(false)
    private let frame = LockIsolated(Self.window)
    private let owner = LockIsolated<@Sendable (CGPoint) -> pid_t?>({ _ in 42 })
    private let bundleID = LockIsolated("com.apple.freeform")
    private let displays = LockIsolated([CGRect(x: 0, y: 0, width: 1920, height: 1080)])

    /// 1 is the window with a button (2) that has a text inside (3), and a canvas (4).
    init() {
        mouse = FakeMouse(clock: clock)
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.add(1, kAXWindowRole, "Untitled", in: 99, frame: Self.window)
        ax.add(2, kAXButtonRole, "Pencil", in: 1, actions: ["AXPress"])
        ax.add(3, kAXStaticTextRole, in: 2)
        ax.add(4, kAXGroupRole, in: 1, frame: Self.window)
    }

    private func engine() -> Engine {
        Engine(
            backend: ax, windows: { [frame] _ in [ScreenGuideWindows.Window(id: 7, frame: frame.value)] },
            environment: { [front, isSecure, bundleID] in
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: front.value, bundleID: bundleID.value, ownBundleID: "own", isTrusted: true,
                    isSecureInputOn: isSecure.value
                )
            },
            clock: clock,
            pointer: ScreenGuidePointerTools(
                pointing: mouse, owners: { [owner] in $0.map(owner.value) }, displays: { [displays] in displays.value }
            )
        )
    }

    private func step(_ operation: ScreenGuideOperation, index: Int = 0, generation: Int = 1) -> ScreenGuideStep {
        ScreenGuideStep(
            generation: generation, index: index, elementID: 0, operation: operation,
            facts: ScreenGuideElementFacts(pid: 42, role: "", frame: CGRect(x: 595, y: 295, width: 110, height: 10))
        )
    }

    /// As the looker does it: what is there is read and becomes part of the step.
    private func shown(_ step: ScreenGuideStep, by engine: Engine) async throws -> ScreenGuideStep {
        var step = step
        step.pointed = try await engine.pointerFacts(run: run, step: step, pid: 42)
        return step
    }

    private func perform(
        _ operation: ScreenGuideOperation, confirmed: Set<ScreenGuideActWarning> = [], before: (Engine) -> Void = { _ in }
    ) async throws -> ScreenGuideStepResult {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        var step = try await shown(step(operation), by: engine)
        step.confirmed = confirmed
        before(engine)
        return await engine.perform(run: run, step: step, pid: 42)
    }

    // MARK: Items marked as disabled

    /// A list (5) with a photo (6) in the middle of the window.
    private func addPhoto(_ role: String = kAXImageRole, in parent: String = kAXListRole) {
        ax.add(5, parent, in: 1, frame: Self.window)
        ax.add(6, role, "18 June 2024", in: 5, frame: CGRect(x: 580, y: 280, width: 40, height: 40), actions: ["AXPress"])
        ax.put(6, kAXEnabledAttribute, .flag(false))
        ax.onPoint.setValue { _ in 6 }
    }

    private func pressPhoto(before: (Engine) -> Void = { _ in }) async throws -> ScreenGuideStepResult {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let photo = try #require(seen.elements.first { $0.facts.name == "18 June 2024" })
        let step = ScreenGuideStep(generation: 1, elementID: photo.id, operation: .press, facts: photo.facts)
        before(engine)
        return await engine.perform(run: run, step: step, pid: 42)
    }

    @Test func aPhotoMarkedAsDisabledIsClickedAndNeverPressed() async throws {
        addPhoto()
        #expect(try await pressPhoto() == .performed(.clicked))
        #expect(ax.calls.value.isEmpty && mouse.presses == 1)
    }

    @Test func aPlaceOnAPhotoCanBeClicked() async throws {
        addPhoto()
        #expect(try await perform(Self.click) == .performed(.clicked))
    }

    @Test func aPhotoUnderSomethingElseIsNotClicked() async throws {
        addPhoto()
        #expect(try await pressPhoto { _ in ax.onPoint.setValue { _ in 2 } } == .performed(.failed))
        #expect(ax.calls.value.isEmpty)
        #expect(mouse.presses == 0)
    }

    /// Nothing is known, so it may be tried again after another look.
    @Test func aPhotoWhoseAppDoesNotAnswerIsLookedAtAgain() async throws {
        addPhoto()
        #expect(try await pressPhoto { _ in ax.isPointSilent.setValue(true) } == .stale)
        #expect(mouse.presses == 0)
    }

    @Test func aPhotoOutsideTheWindowIsNotClicked() async throws {
        addPhoto()
        ax.put(6, kAXPositionAttribute, .point(CGPoint(x: 580, y: 700)))
        #expect(try await pressPhoto() == .performed(.failed))
        #expect(ax.calls.value.isEmpty && mouse.presses == 0)
    }

    /// A picture or a cell in a row may be a button of that row that is really unavailable.
    @Test(arguments: [
        (kAXButtonRole, kAXListRole), (kAXImageRole, kAXGroupRole), (kAXImageRole, kAXRowRole), (kAXImageRole, kAXCellRole), (kAXCellRole, kAXRowRole),
        (kAXCellRole, kAXGroupRole),
    ])
    func otherControlsMarkedAsDisabledAreNot(role: String, parent: String) async throws {
        addPhoto(role, in: parent)
        #expect(try await pressPhoto() == .refused(.disabled))
        #expect(try await perform(Self.click) == .refused(.disabled))
        #expect(ax.calls.value.isEmpty && mouse.presses == 0)
    }

    // MARK: Done

    @Test func aClickLandsWhereThePictureShowsIt() async throws {
        #expect(try await perform(.click(Self.place, count: 2)) == .performed(.clicked))
        let place = CGPoint(x: 600, y: 300)
        #expect(mouse.events == [
            .move(place), .down(place, count: 1), .up(place, count: 1), .down(place, count: 2), .up(place, count: 2), .move(FakeMouse.start),
        ])
        #expect(ax.calls.value.isEmpty)
    }

    @Test func everyStrokeIsDrawn() async throws {
        #expect(try await perform(Self.strokes) == .performed(.drawn))
        #expect(mouse.presses == 2 && mouse.isReleased)
        #expect(mouse.drags.contains(CGPoint(x: 700, y: 300)) && mouse.drags.contains(CGPoint(x: 400, y: 150)))
    }

    /// The very edge belongs to the window's frame.
    @Test func theEdgeIsKeptClearOf() async throws {
        #expect(try await perform(.draw([[.init(x: 0, y: 0), .init(x: 1000, y: 1000)]])) == .performed(.drawn))
        let places = mouse.events.dropLast().map(\.place)
        #expect(places.allSatisfy { Self.window.insetBy(dx: 0.99, dy: 0.99).contains($0) })
    }

    // MARK: A popover over the canvas

    /// 5 is a popover with a tool (6). It hides the canvas until it is dismissed.
    private func openPopover(with role: String = kAXCheckBoxRole) {
        ax.add(5, kAXPopoverRole, in: 2, frame: CGRect(x: 550, y: 200, width: 200, height: 300), actions: ["AXCancel"])
        ax.add(6, role, "Eraser", in: 5, actions: ["AXPress"])
        ax.onPoint.setValue { [ax] _ in ax.elements.value[5] == nil ? 4 : 6 }
        ax.react.setValue { ax, _ in
            ax.elements.withValue { $0[5] = nil; $0[6] = nil }
            return .success
        }
    }

    @Test func aPopoverIsDismissedBeforeDrawing() async throws {
        openPopover()
        #expect(try await perform(Self.draw) == .performed(.drawn))
        #expect(ax.calls.value == ["AXCancel 5"])
    }

    @Test func itStaysForAClickAndForALaterDrawing() async throws {
        openPopover()
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        _ = try await engine.pointerFacts(run: run, step: step(Self.click), pid: 42)
        _ = try await engine.pointerFacts(run: run, step: step(Self.draw, index: 1), pid: 42)
        #expect(ax.calls.value.isEmpty)
    }

    @Test(arguments: [kAXTextFieldRole, kAXTextAreaRole])
    func whatMayHoldTypedTextStaysOpen(role: String) async throws {
        openPopover(with: role)
        #expect(try await perform(Self.draw) == .refused(.notCanvas))
        #expect(ax.calls.value.isEmpty && mouse.presses == 0)
    }

    @Test func oneWithAButtonThatAppliesStaysOpen() async throws {
        openPopover()
        ax.put(5, kAXDefaultButtonAttribute, .node(6))
        #expect(try await perform(Self.draw) == .refused(.notCanvas))
        #expect(ax.calls.value.isEmpty)
    }

    @Test func inABrowserItStaysOpen() async throws {
        openPopover()
        bundleID.setValue("com.apple.Safari")
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        _ = try await engine.pointerFacts(run: run, step: step(Self.draw), pid: 42)
        #expect(ax.calls.value.isEmpty)
    }

    @Test func onePopoverThatDoesNotCloseIsAskedOnce() async throws {
        openPopover()
        ax.react.setValue { _, _ in .success }
        #expect(try await perform(Self.draw) == .refused(.notCanvas))
        #expect(ax.calls.value == ["AXCancel 5"] && mouse.presses == 0)
    }

    @Test func aStopWhileItClosesEndsIt() async throws {
        openPopover()
        let engine = engine()
        ax.react.setValue { [run] _, _ in engine.stop(run); return .success }
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        await #expect(throws: ScreenGuideActEnd.stopped) { try await engine.pointerFacts(run: run, step: step(Self.draw), pid: 42) }
        #expect(ax.calls.value == ["AXCancel 5"] && mouse.presses == 0)
    }

    // MARK: What is there

    @Test func whatLiesUnderThePlaceIsTold() async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        #expect(try await engine.pointerFacts(run: run, step: step(Self.click), pid: 42) == [nil])
        ax.onPoint.setValue { $0.x > 500 ? 2 : nil }
        #expect(try await engine.pointerFacts(run: run, step: step(Self.strokes), pid: 42).map { $0?.name } == ["Pencil", nil])
        #expect(mouse.events.isEmpty)
    }

    /// The text says nothing about a link or a button around it.
    @Test func theControlAroundATextCounts() async throws {
        ax.put(2, kAXTitleAttribute, .text(""))
        ax.put(3, kAXValueAttribute, .text("Delete"))
        ax.onPoint.setValue { _ in 3 }
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let facts = try #require(try await engine.pointerFacts(run: run, step: step(Self.click), pid: 42).first ?? nil)
        #expect(facts.role == kAXButtonRole && facts.name == "Delete")
        #expect(try await perform(Self.click) == .stale)
        #expect(mouse.events.isEmpty)
        #expect(try await perform(Self.click, confirmed: [.deletes]) == .performed(.clicked))
        #expect(mouse.presses == 1)
    }

    @Test func aDialogAroundThePlaceCounts() async throws {
        ax.add(6, kAXSheetRole, in: 1, frame: CGRect(x: 200, y: 100, width: 300, height: 150))
        ax.add(7, kAXStaticTextRole, in: 6, frame: CGRect(x: 210, y: 110, width: 100, height: 20))
        ax.put(7, kAXValueAttribute, .text("Delete this note?"))
        ax.add(8, kAXButtonRole, "OK", in: 6, frame: CGRect(x: 300, y: 200, width: 60, height: 20), actions: ["AXPress"])
        ax.onPoint.setValue { _ in 8 }
        #expect(try await perform(Self.click) == .stale)
        #expect(mouse.events.isEmpty)
        #expect(try await perform(Self.click, confirmed: [.deletes]) == .performed(.clicked))
        #expect(mouse.presses == 1)
    }

    @Test func aBlockedAppIsNotAskedWhatIsThere() async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        front.setValue(1)
        await #expect(throws: ScreenGuideActEnd.blocked(.leftApp)) { try await engine.pointerFacts(run: run, step: step(Self.click), pid: 42) }
        front.setValue(42)
        engine.stop(run)
        await #expect(throws: ScreenGuideActEnd.stopped) { try await engine.pointerFacts(run: run, step: step(Self.click), pid: 42) }
    }

    // MARK: Checked before anything is posted

    @Test func anyChangeSinceItWasShownMeansNothingIsPosted() async throws {
        let changes: [(String, ScreenGuideStepResult, (Self) -> Void)] = [
            ("moved", .stale, { $0.frame.setValue(Self.window.offsetBy(dx: 1, dy: 0)) }),
            ("resized", .stale, { $0.frame.setValue(CGRect(x: 100, y: 50, width: 1001, height: 500)) }),
            ("sheet", .stale, { $0.ax.add(6, kAXSheetRole, in: 1) }),
            ("silent window", .stale, { $0.ax.silent.setValue([1]) }),
            ("other control", .stale, { $0.ax.onPoint.setValue { _ in 2 } }),
            ("silent place", .stale, { $0.ax.isPointSilent.setValue(true) }),
            ("other app", .refused(.leftApp), { $0.front.setValue(1) }),
            ("secure input", .refused(.secureInput), { $0.isSecure.setValue(true) }),
            ("covered", .performed(.failed), { $0.owner.setValue { _ in 77 } }),
            ("nothing there", .performed(.failed), { $0.owner.setValue { _ in nil } }),
            ("second start covered", .performed(.failed), { $0.owner.setValue { $0.x < 400 ? 77 : 42 } }),
            ("off the display", .performed(.failed), { $0.displays.setValue([CGRect(x: 0, y: 0, width: 650, height: 1080)]) }),
            ("no display", .performed(.failed), { $0.displays.setValue([]) }),
        ]
        for (name, expected, change) in changes {
            let test = Self()
            #expect(try await test.perform(Self.strokes) { _ in change(test) } == expected, "\(name)")
            #expect(test.mouse.events.isEmpty, "\(name)")
        }
    }

    @Test func aControlThatBecameRiskyIsNotClicked() async throws {
        ax.onPoint.setValue { _ in 2 }
        #expect(try await perform(Self.click) { _ in ax.put(2, kAXTitleAttribute, .text("Delete")) } == .stale)
        #expect(mouse.events.isEmpty)
    }

    @Test func aStrokeDoesNotBeginOnAButton() async throws {
        ax.onPoint.setValue { _ in 2 }
        #expect(try await perform(Self.draw) == .refused(.notCanvas))
        #expect(mouse.events.isEmpty)
    }

    /// The user has just clicked Confirm, and the hand is still moving.
    @Test func itWaitsForAHandThatComesToRest() async throws {
        mouse.handMoves(from: .zero, x: 0.1)
        clock.schedule(at: .milliseconds(700)) { [mouse] in mouse.handMoves(from: .seconds(600), x: 0) }
        #expect(try await perform(Self.click) == .performed(.clicked))
        #expect(try #require(mouse.times.first) >= .milliseconds(1000))
        let test = Self()
        test.mouse.handMoves(from: .zero, x: 0.1)
        #expect(try await test.perform(Self.click) == .userTookOver)
        #expect(test.mouse.events.isEmpty && test.clock.elapsed <= .seconds(5))
    }

    /// A drag there would move a file or a message.
    @Test(arguments: [600, 700]) func aStrokeNeitherBeginsNorEndsInAList(x: CGFloat) async throws {
        ax.add(6, kAXListRole, "Files", in: 1)
        ax.add(7, kAXGroupRole, in: 6)
        ax.add(8, kAXImageRole, "Letter", in: 7)
        ax.onPoint.setValue { $0.x == x ? 8 : 4 }
        #expect(try await perform(Self.draw) == .refused(.notCanvas))
        #expect(mouse.events.isEmpty)
        #expect(try await perform(Self.click) == .performed(.clicked))
    }

    @Test func aStrokeDoesNotEndInAnotherApp() async throws {
        owner.setValue { $0.x > 650 ? 77 : 42 }
        #expect(try await perform(Self.draw) == .performed(.failed))
        #expect(mouse.events.isEmpty)
    }

    /// The first drawing has become a thing of its own, and the second one begins on it.
    @Test func aLaterDrawingMayBeginOnWhatWasDrawn() async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let first = try await shown(step(Self.draw), by: engine), second = try await shown(step(Self.draw, index: 1), by: engine)
        ax.add(6, kAXImageRole, "Drawing", in: 4)
        mouse.onPost { [ax] event, _ in if case .up = event { ax.onPoint.setValue { _ in 6 } } }
        #expect(await engine.perform(run: run, step: first, pid: 42) == .performed(.drawn))
        #expect(await engine.perform(run: run, step: second, pid: 42) == .performed(.drawn))
        // What must not be drawn on is still judged.
        let third = step(Self.draw, index: 2)
        var judged = third
        judged.pointed = [nil]
        ax.onPoint.setValue { _ in 2 }
        #expect(await engine.perform(run: run, step: judged, pid: 42) == .refused(.notCanvas))
    }

    /// Without what was shown, there is nothing to compare with.
    @Test func aStepThatWasNeverJudgedIsStale() async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        #expect(await engine.perform(run: run, step: step(Self.click), pid: 42) == .stale)
        #expect(mouse.events.isEmpty)
    }

    /// The panel lets the mouse through a moment after the step has begun.
    @Test func itWaitsForThePanel() async throws {
        owner.setValue { [clock] _ in clock.elapsed < .milliseconds(360) ? getpid() : 42 }
        #expect(try await perform(Self.click) == .performed(.clicked))
        let test = Self()
        test.owner.setValue { _ in getpid() }
        #expect(try await test.perform(Self.click) == .performed(.failed))
        #expect(test.mouse.events.isEmpty && test.clock.elapsed <= .milliseconds(500))
    }

    // MARK: In place of a press

    /// Presses "Pencil", at 200|100, in an app that answers with this error.
    private func press(
        answer: AXError = .attributeUnsupported, doing: @escaping @Sendable (FakeAX) -> Void = { _ in }, before: (Engine) -> Void = { _ in }
    ) async throws -> ScreenGuideStepResult {
        ax.add(2, kAXButtonRole, "Pencil", in: 1, frame: CGRect(x: 160, y: 90, width: 80, height: 20), actions: ["AXPress"])
        if ax.onPoint.value(CGPoint(x: 200, y: 100)) == nil { ax.onPoint.setValue { $0 == CGPoint(x: 200, y: 100) ? 2 : nil } }
        ax.react.setValue { ax, _ in doing(ax); return answer }
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let button = try #require(seen.elements.first { $0.facts.name == "Pencil" })
        before(engine)
        return await engine.perform(
            run: run, step: ScreenGuideStep(generation: 1, elementID: button.id, operation: .press, facts: button.facts), pid: 42
        )
    }

    @Test(arguments: [AXError.attributeUnsupported, .actionUnsupported, .notImplemented])
    func aRefusedPressBecomesAClick(answer: AXError) async throws {
        #expect(try await press(answer: answer) == .performed(.clicked))
        let place = CGPoint(x: 200, y: 100)
        #expect(mouse.events == [.move(place), .down(place, count: 1), .up(place, count: 1), .move(FakeMouse.start)])
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func whatTheClickDidIsReported() async throws {
        mouse.onPost { [ax] event, _ in if case .up = event { ax.add(6, kAXSheetRole, in: 1) } }
        #expect(try await press() == .performed(.windowChanged))
        #expect(mouse.presses == 1)
    }

    @Test(arguments: [AXError.success, .cannotComplete, .failure, .invalidUIElement, .illegalArgument])
    func noOtherAnswerLeadsToAClick(answer: AXError) async throws {
        _ = try await press(answer: answer)
        #expect(mouse.events.isEmpty)
    }

    /// The app says no and does it all the same. A click would do it twice.
    @Test func aPressThatWorkedAfterAllIsNotRepeated() async throws {
        #expect(try await press(doing: { $0.add(6, kAXSheetRole, in: 1) }) == .unanswered(.windowChanged))
        let elsewhere = Self()
        #expect(try await elsewhere.press(doing: { ax in
            ax.add(7, kAXStaticTextRole, in: 1, frame: CGRect(x: 300, y: 200, width: 50, height: 20))
            ax.put(7, kAXValueAttribute, .text("1"))
        }) == .unanswered(.unconfirmed))
        #expect(mouse.events.isEmpty && elsewhere.mouse.events.isEmpty)
    }

    /// While the engine waits, and while the pointer has to rest.
    @Test(arguments: ["text", "title", "sheet"], [400, 900])
    func aPressThatWorksLateIsNotRepeated(change: String, delay: Int) async throws {
        let result = try await press(doing: { [clock] ax in
            clock.schedule(at: clock.elapsed + .milliseconds(delay)) {
                switch change {
                case "text":
                    ax.add(7, kAXStaticTextRole, in: 1, frame: CGRect(x: 300, y: 200, width: 50, height: 20))
                    ax.put(7, kAXValueAttribute, .text("1"))
                case "title": ax.put(1, kAXTitleAttribute, .text("Next"))
                default: ax.add(6, kAXSheetRole, in: 1)
                }
            }
        })
        #expect(result == .unanswered(.unconfirmed) && mouse.events.isEmpty)
    }

    @Test func aWindowThatIsNotListedInFullIsNotClicked() async throws {
        for number in 0..<80 {
            ax.add(100 + number, kAXStaticTextRole, in: 1, frame: CGRect(x: 300, y: 60 + number * 5, width: 50, height: 4))
            ax.put(100 + number, kAXValueAttribute, .text("Text \(number)"))
        }
        #expect(try await press() == .unanswered(.unconfirmed) && mouse.events.isEmpty)
    }

    @Test(arguments: [100, 600, 900]) func aStopOnTheWayPreventsTheClick(delay: Int) async throws {
        let engine = LockIsolated<Engine?>(nil)
        _ = try await press(doing: { [clock, run] _ in
            clock.schedule(at: clock.elapsed + .milliseconds(delay)) { engine.value?.stop(run) }
        }, before: { engine.setValue($0) })
        #expect(mouse.events.isEmpty)
    }

    /// The reply cannot go on, because the engine has forgotten the window.
    @Test func aControlThatTheClickChangedIsReportedAsClicked() async throws {
        mouse.onPost { [ax] event, _ in if case .up = event { ax.put(2, kAXTitleAttribute, .text("Pen")) } }
        #expect(try await press() == .performed(.clicked))
    }

    @Test func theClickPassesTheChecksOfThePointer() async throws {
        let changes: [(String, ScreenGuideStepResult, @Sendable (Self) -> Void)] = [
            ("another control", .unanswered(.unconfirmed), { $0.ax.onPoint.setValue { _ in 4 } }),
            ("nothing", .unanswered(.unconfirmed), { $0.ax.onPoint.setValue { _ in nil } }),
            ("silent place", .unanswered(.unconfirmed), { $0.ax.isPointSilent.setValue(true) }),
            ("covered", .performed(.failed), { $0.owner.setValue { _ in 77 } }),
            ("off the display", .performed(.failed), { $0.displays.setValue([]) }),
            ("other app", .refused(.leftApp), { $0.front.setValue(1) }),
            ("secure input", .refused(.secureInput), { $0.isSecure.setValue(true) }),
            ("hand on the mouse", .userTookOver, { $0.mouse.handMoves(from: .zero, x: 0.1) }),
        ]
        for (name, expected, change) in changes {
            let test = Self()
            #expect(try await test.press(doing: { _ in change(test) }) == expected, "\(name)")
            #expect(test.mouse.presses == 0, "\(name)")
        }
    }

    @Test(arguments: [(true, "com.apple.freeform"), (true, "com.apple.Safari"), (false, "com.apple.freeform")])
    func onlyADeletionThatWasConfirmedIsDone(isDone: Bool, app: String) async throws {
        for answer in [AXError.success, .attributeUnsupported] {
            let test = Self()
            test.bundleID.setValue(app)
            test.ax.add(5, kAXButtonRole, "Delete", in: 1, frame: CGRect(x: 160, y: 90, width: 80, height: 20), actions: ["AXPress"])
            test.ax.onPoint.setValue { $0 == CGPoint(x: 200, y: 100) ? 5 : nil }
            test.ax.react.setValue { _, _ in answer }
            let engine = test.engine()
            let seen = try await engine.observe(run: test.run, generation: 1, pid: 42)
            let button = try #require(seen.elements.first { $0.facts.name == "Delete" })
            var step = ScreenGuideStep(generation: 1, elementID: button.id, operation: .press, facts: button.facts)
            step.confirmed = isDone ? [.deletes] : [.risky]
            let result = await engine.perform(run: test.run, step: step, pid: 42)
            #expect(result == (!isDone ? .stale : answer == .success ? .performed(.unconfirmed) : .performed(.clicked)))
            #expect(test.ax.calls.value.count == (isDone ? 1 : 0) && test.mouse.presses == (isDone && answer != .success ? 1 : 0))
        }
    }

    @Test func aStopAfterTheRefusalPreventsTheClick() async throws {
        let engine = LockIsolated<Engine?>(nil)
        _ = try await press(doing: { [run] _ in engine.value?.stop(run) }, before: { engine.setValue($0) })
        #expect(mouse.events.isEmpty)
    }

    /// The window has changed since it was read, so nothing tells whether the refused press worked.
    @Test func aLaterPressOfAReplyIsNotClicked() async throws {
        ax.add(5, kAXButtonRole, "Marker", in: 1, frame: CGRect(x: 260, y: 90, width: 80, height: 20), actions: ["AXPress"])
        ax.onPoint.setValue { _ in 5 }
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        func step(_ name: String, _ index: Int) throws -> ScreenGuideStep {
            let found = try #require(seen.elements.first { $0.facts.name == name })
            return ScreenGuideStep(generation: 1, index: index, elementID: found.id, operation: .press, facts: found.facts)
        }
        #expect(await engine.perform(run: run, step: try step("Pencil", 0), pid: 42) == .performed(.unconfirmed))
        ax.react.setValue { _, _ in .attributeUnsupported }
        let later = await engine.perform(run: run, step: try step("Marker", 1), pid: 42)
        #expect(later == .performed(.failed), "\(later)")
        #expect(mouse.events.isEmpty)
    }

    // MARK: Changes on the way

    /// After the pointer has arrived and before it goes down.
    @Test func whatAppearsUnderThePointerPreventsThePress() async throws {
        mouse.onPost { [ax] event, _ in if case .move = event { ax.onPoint.setValue { _ in 2 } } }
        #expect(try await perform(Self.click) == .stale)
        #expect(mouse.presses == 0 && mouse.events.last == .move(FakeMouse.start))
    }

    /// The click on Confirm closed the menu.
    @Test func aPlaceInAMenuThatClosedIsLeftToTheUser() async throws {
        ax.add(6, kAXMenuRole, in: 2)
        ax.add(7, kAXMenuItemRole, "Large", in: 6, frame: CGRect(x: 160, y: 90, width: 80, height: 20), actions: ["AXPress"])
        ax.onPoint.setValue { _ in 7 }
        #expect(try await perform(Self.click) { _ in ax.onPoint.setValue { _ in nil } } == .handOver(.opensMenu))
        #expect(mouse.presses == 0)
    }

    @Test(arguments: ["window", "front", "cover", "button"]) func aChangeBetweenStrokesEndsTheDrawing(change: String) async throws {
        mouse.onPost { [frame, front, owner, ax] event, _ in
            guard case .up = event else { return }
            switch change {
            case "window": frame.setValue(Self.window.offsetBy(dx: 5, dy: 0))
            case "front": front.setValue(1)
            case "cover": owner.setValue { _ in 77 }
            default: ax.onPoint.setValue { _ in 2 }
            }
        }
        // Something was drawn, so it must not look as if nothing had happened.
        #expect(try await perform(Self.strokes) == .performed(.unconfirmed))
        #expect(mouse.presses == 1 && mouse.isReleased)
    }

    @Test func aHandOnTheMouseEndsIt() async throws {
        mouse.handMoves(from: .milliseconds(400), x: 0, y: 2)
        #expect(try await perform(Self.strokes) == .userTookOver)
        #expect(mouse.presses == 1 && mouse.isReleased)
        let test = Self()
        test.mouse.press()
        #expect(try await test.perform(Self.click) == .userTookOver)
        #expect(test.mouse.events.isEmpty)
    }

    @Test(arguments: [1, 2, 5, 30, 40]) func aStopWorksAtOnce(events: Int) async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let step = try await shown(step(Self.strokes), by: engine)
        mouse.onPost { [run] _, count in if count == events { engine.stop(run) } }
        #expect(await engine.perform(run: run, step: step, pid: 42) == (events == 1 ? .skipped : .performed(.unconfirmed)))
        #expect(mouse.isReleased && mouse.events.count <= events + 1)
    }

    @Test func aStoppedRunNeverBegins() async throws {
        #expect(try await perform(Self.click) { $0.stop(run) } == .skipped)
        #expect(mouse.events.isEmpty)
    }

    @Test func aCancelledStepReleasesTheButton() async throws {
        clock.schedule(at: .milliseconds(360)) { withUnsafeCurrentTask { $0?.cancel() } }
        let result = try await Task { try await perform(Self.strokes) }.value
        #expect(result == .performed(.unconfirmed) && mouse.isReleased && mouse.presses == 1)
    }

    // MARK: Following each other

    @Test func onlyDrawingsFollowADrawing() async throws {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let first = try await shown(step(Self.draw), by: engine), second = try await shown(step(Self.draw, index: 1), by: engine)
        let click = try await shown(step(Self.click, index: 2), by: engine)
        #expect(await engine.perform(run: run, step: first, pid: 42) == .performed(.drawn))
        #expect(await engine.perform(run: run, step: second, pid: 42) == .performed(.drawn))
        // The same step again, a click and a control: each would need a new look.
        #expect(await engine.perform(run: run, step: second, pid: 42) == .stale)
        #expect(await engine.perform(run: run, step: click, pid: 42) == .stale)
        let button = try #require(seen.elements.first { $0.facts.name == "Pencil" })
        let press = ScreenGuideStep(generation: 1, index: 3, elementID: button.id, operation: .press, facts: button.facts)
        #expect(await engine.perform(run: run, step: press, pid: 42) == .stale)
        #expect(mouse.presses == 2 && ax.calls.value.isEmpty)
    }

    @Test func nothingFollowsAClickOrAPress() async throws {
        let engine = engine()
        let seen = try await engine.observe(run: run, generation: 1, pid: 42)
        let click = try await shown(step(Self.click), by: engine), draw = try await shown(step(Self.draw, index: 1), by: engine)
        #expect(await engine.perform(run: run, step: click, pid: 42) == .performed(.clicked))
        #expect(await engine.perform(run: run, step: draw, pid: 42) == .stale)
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let button = try #require(seen.elements.first { $0.facts.name == "Pencil" })
        let press = ScreenGuideStep(generation: 1, elementID: button.id, operation: .press, facts: button.facts)
        #expect(await engine.perform(run: run, step: press, pid: 42) == .performed(.unconfirmed))
        #expect(await engine.perform(run: run, step: draw, pid: 42) == .stale)
        #expect(mouse.presses == 1)
    }

    // MARK: While the pointer moves, the engine is free

    /// Calls the engine from the middle of a stroke and waits for the answer before the stroke goes on.
    private func during<Answer: Sendable>(
        _ ask: @escaping @Sendable (Engine, ScreenGuideStep, ScreenGuideStep) async -> Answer
    ) async throws -> (answer: Answer?, result: ScreenGuideStepResult) {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let step = try await shown(step(Self.draw), by: engine), next = try await shown(self.step(Self.draw, index: 1), by: engine)
        let answer = LockIsolated<Answer?>(nil)
        // The stroke waits for the answer inside a sleep. If it held the engine, there would never be one.
        clock.schedule(at: .milliseconds(400)) { [mouse] in
            #expect(mouse.presses == 1 && !mouse.isReleased)
            let value = await ask(engine, step, next)
            answer.setValue(value)
        }
        let result = await engine.perform(run: run, step: step, pid: 42)
        return (answer.value, result)
    }

    @Test func noOtherStepBeginsBesideAStroke() async throws {
        let (answers, result) = try await during { [run] engine, step, next in
            [await engine.perform(run: run, step: step, pid: 42), await engine.perform(run: run, step: next, pid: 42)]
        }
        #expect(answers == [.stale, .stale] && result == .performed(.drawn))
        #expect(mouse.presses == 1 && mouse.isReleased)
    }

    /// Nor does the attempt make the engine forget the observation.
    @Test func noNewLookBeginsBesideAStroke() async throws {
        let (error, result) = try await during { [run] engine, _, _ -> ScreenGuideActEnd? in
            do { _ = try await engine.observe(run: run, generation: 2, pid: 42); return nil } catch { return error as? ScreenGuideActEnd }
        }
        #expect(error == .some(.stopped) && result == .performed(.drawn))
    }

    /// The model goes on writing while its first drawing is under way.
    @Test func theNextDrawingCanBeJudgedMeanwhile() async throws {
        let (facts, result) = try await during { [run] engine, _, next in try? await engine.pointerFacts(run: run, step: next, pid: 42).count }
        #expect(facts == .some(1) && result == .performed(.drawn))
    }

    /// The user stops a drawing and asks for something else at once.
    @Test func aNewRunLooksOnlyWhenTheButtonIsUp() async throws {
        let engine = engine()
        _ = try await engine.observe(run: run, generation: 1, pid: 42)
        let step = try await shown(step(Self.draw), by: engine)
        let look = LockIsolated<Task<Bool, any Error>?>(nil)
        mouse.onPost { [run, mouse] _, count in
            guard count == 10 else { return }
            engine.stop(run)
            look.setValue(Task.detached {
                _ = try await engine.observe(run: UUID(), generation: 1, pid: 42)
                return mouse.isReleased
            })
        }
        #expect(await engine.perform(run: run, step: step, pid: 42) == .performed(.unconfirmed))
        #expect(try await look.value?.value == true)
    }
}
