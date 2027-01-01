#if os(macOS)
import AppKit
import ComposableArchitecture
import SwiftUI
import Testing
@testable import HomeAssistant

@MainActor
struct HomeAssistantEntityRowTests {
    private func find(in view: NSView?) -> NSSwitch? {
        if let found = view as? NSSwitch { return found }
        return view?.subviews.lazy.compactMap { find(in: $0) }.first
    }

    /// A row that is an optional view makes the lazy stack create and keep every row it scrolls past. With 2,000
    /// entities, each batch of states then took 0.2 s.
    @Test func rowsAreAlwaysOneView() {
        #expect(!(HomeAssistantEntityRow.Body.self is any ExpressibleByNilLiteral.Type))
        #expect(!(HomeAssistantSelectionRow.Body.self is any ExpressibleByNilLiteral.Type))
    }

    /// AppKit flips a switch on a click. Only Home Assistant may change what it shows, also for a second click
    /// while the first call runs and after a refusal.
    @Test func aSwitchNeverShowsTheWish() async throws {
        let fake = FakeHomeAssistant()
        fake.holdCalls()
        let pump = try makeEntity("switch.pump", state: .off)
        var state = HomeAssistantFeature.State(server: try server("ha.local"))
        state.phase = .connected
        state.home.entities = [pump.id: pump]
        let store = Store(initialState: state) {
            HomeAssistantFeature()
        } withDependencies: {
            fake.install(in: &$0, clock: TestClock())
        }

        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 80), styleMask: .borderless, backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        defer { window.close() }
        window.contentView = NSHostingView(rootView: HomeAssistantEntityRow(store: store, id: pump.id))
        window.orderFrontRegardless()
        await reached("The switch is there") { find(in: window.contentView) != nil }
        let control = try #require(find(in: window.contentView))

        for _ in 0..<2 {
            control.performClick(nil)
            await reached("The click arrives") { !store.inFlight.isEmpty }
            #expect(control.state == .off)
        }
        await reached("The call is sent") { fake.services == ["turn_on"] }
        fake.finishCall(.rejected(code: "no"))
        await reached("The waiting wish follows") { fake.services.count == 2 }
        fake.finishCall(.rejected(code: "no"))
        await reached("It is refused") { store.inFlight.isEmpty }
        window.layoutIfNeeded()
        #expect(control.state == .off)

        var on = pump
        on.state = .on
        store.send(.update(.init(generation: 0, event: .changed([on], removed: []))))
        await reached("The reported state is shown") { control.state == .on }
    }
}
#endif
