//
//  OnlyControlReducer+Modules.swift
//  OnlySwitch
//

import ComposableArchitecture
import Foundation
import OnlyAgent
import OnlyControl

extension OnlyControlReducer {
    /// Layout actions that change which modules are shown or whether the page is being edited.
    func reduceLayout(_ state: inout State, _ action: OnlyControlLayoutFeature.Action) -> EffectOf<Self> {
        switch action {
        case .editTapped:
            // The gallery lists the apps that play audio right now.
            return .merge(state.layout.isEditing ? .send(.refreshCatalog) : .none, modulesChanged(&state))
        case .doneTapped, .addTapped, .removeTapped, .resizeTapped, .resetTapped, .moveEnded, .catalogUpdated,
             .delegate(.editingChanged):
            return modulesChanged(&state)
        case let .delegate(.openDetails(kind)):
            guard let section = SectionBar.Section.detailSection(for: kind),
                  state.availableSections.contains(section) else { return .none }
            return .send(.selectedSectionChanged(section))
        case .task, .searchQueryChanged, .moveModules, .moveByOne, .moduleActivated:
            return .none
        }
    }

    func refreshCatalog(_ state: State) -> EffectOf<Self> {
        let items = state.dashboard.items.elements
        let prefix = "mixer.app."
        let storedMixerIDs = state.layout.layout.entries.map(\.id)
            .filter { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
        let storedEntityIDs = state.layout.layout.entries.compactMap { entry -> String? in
            guard case let .homeAssistant(entityID) = OnlyControlModuleKind(persistentID: entry.id) else { return nil }
            return entityID
        }
        return .run { @MainActor [host] send in
            await send(.catalogInputLoaded(host.catalogInput(items, storedMixerIDs, storedEntityIDs)))
        }
    }

    /// Listens while the view exists. A repeated `.task` replaces the subscription.
    func homeAssistantCatalogListener() -> EffectOf<Self> {
        .run { @MainActor [host] send in
            for await _ in host.homeAssistantCatalogChanges() {
                send(.homeAssistantCatalogChanged)
            }
        }
        .cancellable(id: CancelID.homeAssistantCatalog, cancelInFlight: true)
    }

    /// One formula for System Monitor visibility: the monitor tab or a status module on the Controls page.
    func monitorVisibility(_ state: State) -> Bool {
        state.selectedSection == .systemMonitor || state.moduleDemand.systemStatus
    }

    /// Sends a visibility change only when the monitor does not already match.
    func syncMonitorVisibility(_ state: State) -> EffectOf<Self> {
        let visible = monitorVisibility(state)
        return visible == state.systemMonitor.isVisible ? .none : .send(.systemMonitor(.visibilityChanged(visible)))
    }

    func modulesChanged(_ state: inout State) -> EffectOf<Self> {
        let demand = updateModuleDemand(&state)
        return .merge(demand, syncMonitorVisibility(state))
    }

    /// Starts or stops exactly the work whose demand flag changed. Does not touch the System Monitor.
    func updateModuleDemand(_ state: inout State) -> EffectOf<Self> {
        let new = OnlyControlModuleDemand.current(
            isWindowVisible: state.isWindowVisible,
            isControlsPageSelected: state.selectedSection == .controls,
            isEditing: state.layout.isEditing,
            modules: state.layout.modules
        )
        let old = state.moduleDemand
        guard new != old else { return .none }
        state.moduleDemand = new

        var effects: [EffectOf<Self>] = []
        if new.soundMixer != old.soundMixer {
            let active = new.soundMixer
            effects.append(.run { @MainActor [host] _ in host.setSoundMixerActive(active) })
        }
        if new.brightness != old.brightness {
            let active = new.brightness
            effects.append(.run { @MainActor [host] _ in host.setBrightnessActive(active) })
        }
        if new.menuBarSpacing != old.menuBarSpacing {
            let active = new.menuBarSpacing
            effects.append(.run { @MainActor [host] _ in host.setMenuBarSpacingActive(active) })
        }
        if new.homeAssistant != old.homeAssistant {
            let active = new.homeAssistant
            effects.append(.run { @MainActor [host] _ in host.setHomeAssistantActive(active) })
        }
        if new.agents != old.agents {
            let now = now
            let gainsClaude = new.agents.contains(.claude) && !old.agents.contains(.claude)
            let gainsCodex = new.agents.contains(.codex) && !old.agents.contains(.codex)
            if gainsClaude, OnlyControlUsageRefreshPolicy.shouldRefresh(lastFetchedAt: state.claudeUsage.snapshot?.fetchedAt, now: now) {
                effects.append(.send(.claudeUsage(.task)))
            }
            if gainsCodex, OnlyControlUsageRefreshPolicy.shouldRefresh(lastFetchedAt: state.codexUsage.snapshot?.fetchedAt, now: now) {
                effects.append(.send(.codexUsage(.task)))
            }
            if old.agents.contains(.claude), !new.agents.contains(.claude) {
                effects.append(.send(.claudeUsage(.cancel)))
            }
        }
        if new.mediaSources != old.mediaSources {
            effects.append(.send(.nowPlaying(.setActiveSources(new.mediaSources))))
        }
        return .merge(effects)
    }
}

extension SectionBar.Section {
    /// The full tab that shows more detail for a summary module, if there is one.
    static func detailSection(for kind: OnlyControlModuleKind) -> SectionBar.Section? {
        switch kind {
        case .soundMixer: .soundMixer
        case .brightness: .brightness
        case .menuBarSpacing: .menuBarSpacing
        case .agentUsage(.claude): .claudeUsage
        case .agentUsage(.codex): .codexUsage
        case .systemStatus: .systemMonitor
        case .control, .mediaPlayer: nil
        case .homeAssistant: .homeAssistant
        }
    }
}

enum OnlyControlUsageRefreshPolicy {
    static let minimumInterval: TimeInterval = 5 * 60

    /// Usage modules show cached values, so a fetch happens at most once per interval.
    static func shouldRefresh(lastFetchedAt: Date?, now: Date) -> Bool {
        guard let lastFetchedAt else { return true }
        return now.timeIntervalSince(lastFetchedAt) >= minimumInterval
    }
}
