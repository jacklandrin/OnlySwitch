import Extensions
import Foundation
import Testing
@testable import AppFeature

@MainActor
struct MenuBarBackgroundSuppressorTests {
    @MainActor
    final class Harness {
        var shown: Bool?
        var calls: [Bool] = []
        let defaults: UserDefaults

        init(shown: Bool?, defaults: UserDefaults) {
            self.shown = shown
            self.defaults = defaults
        }

        var restoreFlag: Bool {
            defaults.bool(forKey: UserDefaults.Key.hideTopNotchRestoresMenuBarBackground)
        }

        func makeSuppressor() -> MenuBarBackgroundSuppressor {
            MenuBarBackgroundSuppressor(
                client: MenuBarBackgroundClient(
                    isShown: { self.shown },
                    setShown: { self.shown = $0; self.calls.append($0) }
                ),
                defaults: defaults
            )
        }
    }

    /// Runs `body` with an isolated defaults suite that is removed afterwards.
    private func withHarness(shown: Bool?, _ body: (Harness) throws -> Void) throws {
        let suite = "MenuBarBackgroundSuppressorTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(Harness(shown: shown, defaults: defaults))
    }

    @Test("A shown background is hidden, then shown again")
    func hidesAndRestores() throws {
        try withHarness(shown: true) { harness in
            let sut = harness.makeSuppressor()
            sut.setSuppressed(true)
            #expect(harness.calls == [false])
            #expect(harness.restoreFlag)

            sut.setSuppressed(false)
            #expect(harness.calls == [false, true])
            #expect(!harness.restoreFlag)
        }
    }

    @Test("A hidden or unavailable background is left alone", arguments: [false, nil] as [Bool?])
    func leavesAlone(shown: Bool?) throws {
        try withHarness(shown: shown) { harness in
            let sut = harness.makeSuppressor()
            sut.setSuppressed(true)
            #expect(!harness.restoreFlag)
            sut.setSuppressed(false)
            #expect(harness.calls.isEmpty)
        }
    }

    @Test("Repeated suppression hides once and still restores")
    func repeatedSuppression() throws {
        try withHarness(shown: true) { harness in
            let sut = harness.makeSuppressor()
            sut.setSuppressed(true)
            sut.setSuppressed(true)
            #expect(harness.calls == [false])

            sut.setSuppressed(false)
            #expect(harness.calls == [false, true])
        }
    }

    @Test("A relaunched app restores the background")
    func restoresAfterRelaunch() throws {
        try withHarness(shown: true) { harness in
            harness.makeSuppressor().setSuppressed(true)
            harness.makeSuppressor().setSuppressed(false)
            #expect(harness.calls == [false, true])
            #expect(!harness.restoreFlag)
        }
    }

    @Test("Unsuppressing without prior suppression does nothing", arguments: [true, false])
    func unsuppressOnly(shown: Bool) throws {
        try withHarness(shown: shown) { harness in
            harness.makeSuppressor().setSuppressed(false)
            #expect(harness.calls.isEmpty)
        }
    }

    @Test("A background turned back on while suppressed is hidden again")
    func hidesAgainAfterUserChange() throws {
        try withHarness(shown: true) { harness in
            let sut = harness.makeSuppressor()
            sut.setSuppressed(true)
            harness.shown = true
            sut.setSuppressed(true)
            #expect(harness.calls == [false, false])

            sut.setSuppressed(false)
            #expect(harness.calls == [false, false, true])
        }
    }
}
