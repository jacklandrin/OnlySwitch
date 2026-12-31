import ComposableArchitecture
import Foundation
import OnlyControl
import Testing
@testable import AppFeature

@MainActor
struct OnlyControlSectionJumpTests {
    @Test func detailSectionMapping() {
        #expect(SectionBar.Section.detailSection(for: .soundMixer(.system)) == .soundMixer)
        #expect(SectionBar.Section.detailSection(for: .soundMixer(.app(bundleID: "com.spotify.client"))) == .soundMixer)
        #expect(SectionBar.Section.detailSection(for: .brightness) == .brightness)
        #expect(SectionBar.Section.detailSection(for: .menuBarSpacing) == .menuBarSpacing)
        #expect(SectionBar.Section.detailSection(for: .agentUsage(.claude)) == .claudeUsage)
        #expect(SectionBar.Section.detailSection(for: .agentUsage(.codex)) == .codexUsage)
        #expect(SectionBar.Section.detailSection(for: .systemStatus(.disk)) == .systemMonitor)
        #expect(SectionBar.Section.detailSection(for: .mediaPlayer(.radio)) == nil)
        #expect(SectionBar.Section.detailSection(for: .control(.init(unit: .builtIn, id: "1"))) == nil)
    }

    @Test(arguments: OnlyControlStatusMetric.allCases)
    func everyStatusMetricOpensTheMonitor(metric: OnlyControlStatusMetric) {
        #expect(SectionBar.Section.detailSection(for: .systemStatus(metric)) == .systemMonitor)
    }

    @Test func openDetailsSwitchesOnlyToAvailableSections() async {
        var initial = OnlyControlReducer.State()
        initial.availableSections = [.controls, .brightness]
        let store = TestStore(initialState: initial) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.layout(.delegate(.openDetails(.brightness))))
        await store.skipReceivedActions()
        #expect(store.state.selectedSection == .brightness)
        await store.send(.layout(.delegate(.openDetails(.agentUsage(.claude)))))
        #expect(store.state.selectedSection == .brightness)
        await store.send(.layout(.delegate(.openDetails(.mediaPlayer(.spotify)))))
        #expect(store.state.selectedSection == .brightness)
        await store.finish()
    }

    @Test func activatingAModuleOutsideEditModeJumpsToItsTab() async {
        var initial = OnlyControlReducer.State()
        initial.availableSections = [.controls, .systemMonitor]
        initial.layout = .init(storage: .loaded)
        let store = TestStore(initialState: initial) { OnlyControlReducer() } withDependencies: {
            $0.systemMonitor.snapshots = { AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        await store.send(.layout(.moduleActivated(.systemStatus(.cpu))))
        await store.skipReceivedActions()
        #expect(store.state.selectedSection == .systemMonitor)
        await store.send(.selectedSectionChanged(.controls))
        await store.skipReceivedActions()
        await store.finish()
    }

    @Test func availableSectionsAreStored() async {
        let store = TestStore(initialState: OnlyControlReducer.State()) { OnlyControlReducer() }
        await store.send(.availableSectionsChanged([.controls, .brightness, .claudeUsage])) {
            $0.availableSections = [.controls, .brightness, .claudeUsage]
        }
    }
}
