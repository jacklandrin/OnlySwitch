import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import ScreenGuide
import Testing
@testable import AppFeature

/// `AXConfirm` in place of Return.
@Suite(.timeLimit(.minutes(1)))
struct ScreenGuideActSubmitEngineTests {
    private static let window = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let ax = FakeAX()
    private let run = UUID()

    init() {
        ax.put(0, kAXWindowsAttribute, .nodes([1]))
        ax.add(1, kAXWindowRole, "Page", in: 99, frame: Self.window)
        ax.add(2, kAXTextFieldRole, "Search", in: 1, actions: [kAXConfirmAction], settable: [kAXValueAttribute, kAXFocusedAttribute])
        ax.put(2, kAXValueAttribute, .text("weather"))
        ax.put(2, kAXNumberOfCharactersAttribute, .number(7))
        ax.put(2, kAXSubroleAttribute, .text("AXSearchField"))
        ax.put(2, kAXFocusedAttribute, .flag(false))
    }

    private func submit(before: () -> Void = {}) async throws -> ScreenGuideStepResult {
        let engine = ScreenGuideActEngine(
            backend: ax, windows: { _ in [ScreenGuideWindows.Window(id: 7, frame: Self.window)] },
            environment: {
                ScreenGuideActEnvironment(
                    targetPID: $0, frontPID: 42, bundleID: "com.apple.Safari", ownBundleID: "own", isTrusted: true, isSecureInputOn: false
                )
            },
            clock: JumpingClock()
        )
        let element = try #require(try await engine.observe(run: run, generation: 1, pid: 42).elements.first { $0.facts.isText })
        before()
        return await engine.perform(
            run: run, step: ScreenGuideStep(generation: 1, elementID: element.id, operation: .submit, facts: element.facts), pid: 42
        )
    }

    private func onFocus(_ text: String) {
        ax.react.setValue { ax, call in
            if call.hasPrefix("focus") {
                ax.put(2, kAXFocusedAttribute, .flag(true))
                ax.put(2, kAXValueAttribute, .text(text))
            } else {
                ax.put(2, kAXValueAttribute, .text("https://example.com"))
            }
            return .success
        }
    }

    @Test func theCursorIsPlacedAndTheFieldSubmitted() async throws {
        onFocus("weather")
        #expect(try await submit() == .performed(.changed))
        #expect(ax.calls.value == ["focus 2", "AXConfirm 2"])
    }

    @Test func aFieldWithTheCursorIsOnlySubmitted() async throws {
        ax.put(2, kAXFocusedAttribute, .flag(true))
        #expect(try await submit() == .performed(.unconfirmed))
        #expect(ax.calls.value == ["AXConfirm 2"])
    }

    /// The user confirmed the text that was shown.
    @Test func anotherTextIsNotSubmitted() async throws {
        onFocus("https://other.example")
        #expect(try await submit() == .stale)
        #expect(ax.calls.value == ["focus 2"])
        let test = Self()
        #expect(try await test.submit(before: { test.ax.put(2, kAXValueAttribute, .text("other")) }) == .stale)
        #expect(test.ax.calls.value.isEmpty)
    }

    @Test func aRefusalIsSaid() async throws {
        ax.react.setValue { _, call in call.hasPrefix("focus") ? .success : .actionUnsupported }
        #expect(try await submit() == .performed(.failed))
    }
}
