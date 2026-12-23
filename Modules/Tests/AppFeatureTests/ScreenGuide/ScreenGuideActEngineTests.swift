import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// An app made of dictionaries. No test touches a real one.
private final class FakeAX: ScreenGuideAXBackend {
    typealias Node = Int
    typealias Value = ScreenGuideAXValue<Int>

    struct Element: Sendable {
        var attributes: [String: UncheckedSendable<Value>] = [:]
        var actions: Set<String> = []
        var settable: Set<String> = []
        var pid: pid_t = 42
    }

    let elements = LockIsolated<[Int: Element]>([:])
    let calls = LockIsolated<[String]>([])
    let secretReads = LockIsolated(0)
    let menuBarReads = LockIsolated(0)
    /// Nodes whose app does not answer in time.
    let silent = LockIsolated<Set<Int>>([])
    /// Runs in place of the other app when something is done to a node.
    let react = LockIsolated<@Sendable (FakeAX, String) -> AXError>({ _, _ in .success })

    func application(_ pid: pid_t) -> Int { 0 }
    func read(_ attributes: [String], of node: Int) -> ScreenGuideAXRead<Int> {
        if attributes.contains(kAXMenuBarAttribute) { menuBarReads.withValue { $0 += 1 } }
        if silent.value.contains(node) { return .unanswered }
        guard let element = elements.value[node] else { return .gone }
        if attributes.contains(kAXValueAttribute), case .text(kAXSecureTextFieldSubrole) = element.attributes[kAXSubroleAttribute]?.value {
            secretReads.withValue { $0 += 1 }
        }
        return .values(element.attributes.filter { attributes.contains($0.key) }.mapValues(\.value))
    }
    func actions(of node: Int) -> Set<String>? { silent.value.contains(node) ? nil : elements.value[node]?.actions ?? [] }
    func isSettable(_ attribute: String, of node: Int) -> Bool { elements.value[node]?.settable.contains(attribute) ?? false }
    func pid(of node: Int) -> pid_t? { elements.value[node]?.pid }
    func perform(_ action: String, on node: Int) -> AXError { did("\(action) \(node)") }
    func set(_ attribute: String, to text: String, of node: Int) -> AXError { did("\(attribute)=\(text) \(node)") }
    func focus(_ node: Int) -> AXError { did("focus \(node)") }
    private func did(_ call: String) -> AXError {
        calls.withValue { $0.append(call) }
        return react.value(self, call)
    }

    func put(_ node: Int, _ attribute: String, _ value: Value) {
        let value = UncheckedSendable(value)
        elements.withValue { $0[node, default: Element()].attributes[attribute] = value }
    }
    func add(
        _ node: Int, _ role: String, _ title: String = "", in parent: Int, frame: CGRect = CGRect(x: 20, y: 20, width: 80, height: 20),
        actions: Set<String> = [], settable: Set<String> = [], pid: pid_t = 42
    ) {
        elements.withValue { $0[node] = Element(actions: actions, settable: settable, pid: pid) }
        put(node, kAXRoleAttribute, .text(role))
        put(node, kAXTitleAttribute, .text(title))
        put(node, kAXPositionAttribute, .point(frame.origin))
        put(node, kAXSizeAttribute, .size(frame.size))
        let siblings: [Int] = if case let .nodes(nodes) = elements.value[parent]?.attributes[kAXChildrenAttribute]?.value { nodes } else { [] }
        put(parent, kAXChildrenAttribute, .nodes(siblings + [node]))
    }
}

struct ScreenGuideActEngineTests {
    private let ax = FakeAX()
    private let run = UUID()
    private let front = LockIsolated<Int32?>(42)
    private let bundle = LockIsolated("com.apple.TextEdit")
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)

    /// 1 is the window with a button (2), a text area (3) and a password (4); 10 is the menu bar.
    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.put(0, kAXMenuBarAttribute, .node(10))
        ax.add(1, kAXWindowRole, "Untitled", in: 99, frame: Self.window)
        ax.add(2, kAXButtonRole, "New", in: 1, actions: ["AXPress"])
        ax.add(3, kAXTextAreaRole, "Body", in: 1, settable: [kAXValueAttribute, kAXFocusedAttribute])
        ax.put(3, kAXValueAttribute, .text("ab"))
        ax.put(3, kAXNumberOfCharactersAttribute, .number(2))
        ax.put(3, kAXSelectedTextRangeAttribute, .range(2..<2))
        ax.add(4, kAXTextFieldRole, "Password", in: 1, settable: [kAXValueAttribute])
        ax.put(4, kAXSubroleAttribute, .text(kAXSecureTextFieldSubrole))
        ax.put(4, kAXValueAttribute, .text("secret"))
        ax.add(10, kAXMenuBarRole, in: 99)
        ax.add(11, kAXMenuBarItemRole, "Apple", in: 10)
        ax.add(12, kAXMenuRole, in: 11)
        ax.add(13, kAXMenuItemRole, "Shut Down…", in: 12, actions: ["AXPress"])
        ax.add(14, kAXMenuBarItemRole, "TextEdit", in: 10)
        ax.add(15, kAXMenuBarItemRole, "File", in: 10, frame: CGRect(x: 90, y: 0, width: 40, height: 30))
        ax.add(16, kAXMenuRole, in: 15)
        ax.add(17, kAXMenuItemRole, "Export…", in: 16, frame: .zero, actions: ["AXPick"])
        ax.add(18, kAXMenuItemRole, "Paste", in: 16, actions: ["AXPress"])
        ax.put(18, kAXEnabledAttribute, .flag(false))
    }

    private func engine() -> ScreenGuideActEngine<FakeAX> {
        ScreenGuideActEngine(
            backend: ax, windows: { _ in [ScreenGuideWindows.Window(id: 7, frame: Self.window)] },
            environment: { [front, bundle] in
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: front.value, bundleID: bundle.value, ownBundleID: "own", isTrusted: true, isSecureInputOn: false
                )
            },
            clock: ImmediateClock()
        )
    }

    private func step(
        _ name: String, _ operation: ScreenGuideOperation, in observation: ScreenGuideObservation, generation: Int = 1
    ) throws -> ScreenGuideStep {
        let element = try #require(observation.elements.first { $0.facts.name == name })
        return ScreenGuideStep(generation: generation, elementID: element.id, operation: operation, facts: element.facts)
    }

    private func perform(
        _ name: String, _ operation: ScreenGuideOperation, before: () -> Void = {}
    ) async throws -> ScreenGuideStepResult {
        let engine = engine()
        let step = try step(name, operation, in: try await engine.observe(run: run, generation: 1, pid: 42))
        before()
        return await engine.perform(run: run, step: step, pid: 42)
    }

    @Test func listsControlsAndMenusWithoutSecrets() async throws {
        let seen = try await engine().observe(run: run, generation: 1, pid: 42)
        #expect(seen.elements.map(\.facts.name) == ["New", "Body", "Export…"])
        #expect(seen.elements.map(\.id) == [1, 2, 3])
        #expect(seen.windowID == 7 && seen.windowTitle == "Untitled" && !seen.isPartial)
        #expect(seen.elements[1].facts.value == "ab" && seen.elements[1].facts.isValueSettable)
        #expect(seen.elements[2].facts.path == ["File"] && seen.elements[2].facts.frame.minX == 90)
        #expect(ax.secretReads.value == 0 && ax.calls.value.isEmpty)
    }

    /// A browser's menus hold page titles from history and bookmarks.
    @Test(arguments: ["com.apple.Safari", "com.google.Chrome", "org.mozilla.firefox", "company.thebrowser.Browser"])
    func aBrowsersMenusAreNeverReadOrListed(browser: String) async throws {
        bundle.setValue(browser)
        // An open menu inside the window, such as the one behind the Back button.
        ax.add(20, kAXMenuRole, in: 1)
        ax.add(21, kAXMenuItemRole, "Private page", in: 20, actions: ["AXPress"])
        ax.add(22, kAXStaticTextRole, "Private bookmark", in: 21)
        let seen = try await engine().observe(run: run, generation: 1, pid: 42)
        #expect(seen.elements.map(\.facts.name) == ["New", "Body"])
        #expect(ax.menuBarReads.value == 0)
        for element in seen.elements {
            let proposal = ScreenGuideModelStep(kind: .chooseMenu(element.id))
            let decision = ScreenGuideActStepValidator.decide(proposal, in: seen, generation: 1, targetPID: 42)
            #expect(decision == .end(.unavailableStep))
        }
    }

    @Test func controlsOfOtherProcessesAreLeftOut() async throws {
        ax.add(5, kAXButtonRole, "Remote", in: 1, actions: ["AXPress"], pid: 43)
        #expect(!(try await engine().observe(run: run, generation: 1, pid: 42)).elements.contains { $0.facts.name == "Remote" })
    }

    @Test func longTextIsNotRead() async throws {
        ax.put(3, kAXNumberOfCharactersAttribute, .number(1_000_000))
        let body = try #require(try await engine().observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.name == "Body" })
        #expect(body.facts.hasLongValue && body.facts.value == nil)
    }

    @Test func aSheetHidesTheWindowBehindIt() async throws {
        ax.add(6, kAXSheetRole, in: 1, frame: CGRect(x: 200, y: 100, width: 300, height: 150))
        ax.add(7, kAXStaticTextRole, in: 6, frame: CGRect(x: 210, y: 110, width: 100, height: 20))
        ax.put(7, kAXValueAttribute, .text("Delete this note?"))
        ax.add(8, kAXButtonRole, "OK", in: 6, frame: CGRect(x: 300, y: 200, width: 60, height: 20), actions: ["AXPress"])
        ax.put(6, kAXDefaultButtonAttribute, .node(8))
        let seen = try await engine().observe(run: run, generation: 1, pid: 42)
        #expect(!seen.elements.contains { $0.facts.name == "New" })
        let ok = try #require(seen.elements.first { $0.facts.name == "OK" })
        #expect(ok.facts.isDefaultButton && ok.facts.dialogTexts == ["Delete this note?"])
        #expect(try await perform("OK", .press) == .handOver(.deletes))
        #expect(ax.calls.value.isEmpty)
    }

    @Test func pressesOnceAndReportsWhatChanged() async throws {
        ax.react.setValue { ax, _ in ax.put(2, kAXTitleAttribute, .text("Newer")); return .success }
        #expect(try await perform("New", .press) == .performed(.changed))
        #expect(ax.calls.value == ["AXPress 2"])
    }

    @Test func picksAMenuItemThatCannotBePressed() async throws {
        ax.react.setValue { ax, _ in ax.elements.withValue { $0[17] = nil }; return .success }
        #expect(try await perform("Export…", .choose) == .performed(.gone))
        #expect(ax.calls.value == ["AXPick 17"])
    }

    @Test func insertsAtTheCaretAndReadsItBack() async throws {
        ax.react.setValue { ax, _ in ax.put(3, kAXValueAttribute, .text("abc")); return .success }
        #expect(try await perform("Body", .insertText("c")) == .performed(.textMatches))
        #expect(ax.calls.value == ["AXSelectedText=c 3"])
    }

    /// The app may have done it although it did not answer.
    @Test func noAnswerIsUncertainAndNeverRepeated() async throws {
        ax.react.setValue { _, _ in .cannotComplete }
        #expect(try await perform("New", .press) == .performed(.unconfirmed))
        #expect(ax.calls.value == ["AXPress 2"])
    }

    /// Silence is not a changed window, and a missing name or action is not a changed control.
    @Test(arguments: [0, 1, 2, 6, 7]) func anAppThatIsBusyAfterwardsProvesNothing(silent: Int) async throws {
        ax.add(5, kAXGroupRole, in: 1)
        ax.add(6, kAXGroupRole, "Tools", in: 5)
        ax.add(7, kAXButtonRole, "Inner", in: 6, actions: ["AXPress"])
        ax.react.setValue { ax, _ in ax.silent.setValue([silent]); return .cannotComplete }
        #expect(try await perform(silent > 5 ? "Inner" : "New", .press) == .performed(.unconfirmed))
    }

    @Test func silenceBeforeTheStepMeansNothingIsDone() async throws {
        #expect(try await perform("New", .press) { ax.silent.setValue([1]) } == .stale)
        #expect(ax.calls.value.isEmpty)
    }

    @Test func aControlThatDidNotAnswerMakesTheListPartial() async throws {
        ax.add(5, kAXGroupRole, in: 1)
        ax.add(6, kAXButtonRole, "Inner", in: 5, actions: ["AXPress"])
        ax.silent.setValue([6])
        #expect(try await engine().observe(run: run, generation: 1, pid: 42).isPartial)
    }

    @Test func aShownPasswordIsNotRead() async throws {
        ax.put(4, kAXSubroleAttribute, .text(""))
        let field = try #require(try await engine().observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.name == "Password" })
        #expect(field.facts.value == nil && field.facts.hasLongValue)
    }

    @Test func contentsThatCannotBeReadAreNotCalledEmpty() async throws {
        ax.elements.withValue { $0[3]?.attributes[kAXValueAttribute] = nil }
        let body = try #require(try await engine().observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.name == "Body" })
        #expect(body.facts.hasLongValue)
    }

    @Test func aDialogsTitleCounts() async throws {
        ax.put(1, kAXTitleAttribute, .text("Delete"))
        ax.put(1, kAXSubroleAttribute, .text(kAXDialogSubrole))
        #expect(try await perform("New", .press) == .handOver(.deletes))
    }

    @Test func aRangeThatOverflowsIsIgnored() {
        #expect(ScreenGuideSystemAX.range(CFRange(location: .max, length: 1)) == nil)
        #expect(ScreenGuideSystemAX.range(CFRange(location: -1, length: 0)) == nil)
        #expect(ScreenGuideSystemAX.range(CFRange(location: 2, length: 3)) == 2..<5)
    }

    @Test func aRefusalIsAFailure() async throws {
        ax.react.setValue { _, _ in .actionUnsupported }
        #expect(try await perform("New", .press) == .performed(.failed))
    }

    @Test func anyChangeSinceTheConfirmationMeansNothingIsDone() async throws {
        let changes: [(FakeAX) -> Void] = [
            { $0.put(2, kAXTitleAttribute, .text("Delete")) }, { $0.put(2, kAXEnabledAttribute, .flag(false)) },
            { $0.put(2, kAXPositionAttribute, .point(CGPoint(x: 200, y: 20))) }, { $0.elements.withValue { $0[2] = nil } },
            { $0.elements.withValue { $0[2]?.pid = 43 } }, { $0.add(6, kAXSheetRole, in: 1) },
        ]
        for change in changes {
            let test = Self()
            #expect(try await test.perform("New", .press) { change(test.ax) } == .stale)
            #expect(test.ax.calls.value.isEmpty)
        }
    }

    @Test func theAppMustStillBeInFrontAndAllowed() async throws {
        #expect(try await perform("New", .press) { front.setValue(1) } == .refused(.leftApp))
        front.setValue(42)
        #expect(try await perform("New", .press) { bundle.setValue("com.apple.Terminal") } == .refused(.deniedApp))
        #expect(ax.calls.value.isEmpty)
        await #expect(throws: ScreenGuideActEnd.blocked(.deniedApp)) { try await engine().observe(run: run, generation: 1, pid: 42) }
    }

    @Test func aStoppedRunDoesNothing() async throws {
        let engine = engine()
        let step = try step("New", .press, in: try await engine.observe(run: run, generation: 1, pid: 42))
        engine.stop(run)
        #expect(await engine.perform(run: run, step: step, pid: 42) == .skipped)
        #expect(ax.calls.value.isEmpty)
    }

    @Test func aStepIsGoodForOneAttemptOfItsOwnObservation() async throws {
        let engine = engine()
        let old = try step("New", .press, in: try await engine.observe(run: run, generation: 1, pid: 42))
        let new = try step("New", .press, in: try await engine.observe(run: run, generation: 2, pid: 42), generation: 2)
        #expect(await engine.perform(run: run, step: old, pid: 42) == .stale)
        #expect(await engine.perform(run: UUID(), step: new, pid: 42) == .stale)
        #expect(ax.calls.value.isEmpty)
        #expect(await engine.perform(run: run, step: new, pid: 42) == .performed(.unconfirmed))
        #expect(await engine.perform(run: run, step: new, pid: 42) == .stale)
        #expect(ax.calls.value == ["AXPress 2"])
    }
}
