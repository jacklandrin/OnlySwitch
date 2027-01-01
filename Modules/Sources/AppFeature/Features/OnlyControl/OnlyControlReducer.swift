//
//  OnlyControl.swift
//  OnlySwitch
//
//  Created by Jacklandrin on 2024/9/21.
//

import ComposableArchitecture
import OnlyControl
import AppKit
import Defines
import Switches
import Extensions
import SystemMonitor
import OnlyAgent
import Tailscale

@Reducer
struct OnlyControlReducer {
    @ObservableState
    struct State: Equatable {
        static func == (lhs: OnlyControlReducer.State, rhs: OnlyControlReducer.State) -> Bool {
            if lhs.dashboard != rhs.dashboard {
                return false
            } else if lhs.blurRadius != rhs.blurRadius {
                return false
            } else if lhs.opacity != rhs.opacity {
                return false
            } else if areArraysEqual(lhs: lhs.allUnits, rhs: rhs.allUnits) == false {
                return false
            } else if lhs.isAirPodsConnected != rhs.isAirPodsConnected {
                return false
            } else if lhs.selectedSection != rhs.selectedSection {
                return false
            } else if lhs.systemMonitor != rhs.systemMonitor {
                return false
            } else if lhs.isWindowVisible != rhs.isWindowVisible {
                return false
            } else if lhs.availableSections != rhs.availableSections {
                return false
            } else if lhs.layout != rhs.layout {
                return false
            } else if lhs.nowPlaying != rhs.nowPlaying {
                return false
            } else if lhs.claudeUsage != rhs.claudeUsage {
                return false
            } else if lhs.codexUsage != rhs.codexUsage {
                return false
            } else if lhs.moduleDemand != rhs.moduleDemand {
                return false
            } else if lhs.airPodsLevels != rhs.airPodsLevels {
                return false
            }

            return true
        }

        private static func areArraysEqual(lhs: [BarProvider], rhs: [BarProvider]) -> Bool {
            guard lhs.count == rhs.count else {
                return false
            }

            for (index, item) in lhs.enumerated() {
                if item.id != rhs[index].id {
                    return false
                }
            }
            return true
        }

        var dashboard: DashboardReducer.State = .init()
        var blurRadius: CGFloat = 20
        var opacity: Double = 0
        var allUnits: [BarProvider] = []
        var switchList: [SwitchBarVM] = []
        var isAirPodsConnected: Bool = false
        var selectedSection: SectionBar.Section = .controls
        var systemMonitor = SystemMonitorReducer.State()
        var isWindowVisible = false
        var availableSections: [SectionBar.Section] = [.controls]
        var layout = OnlyControlLayoutFeature.State()
        var nowPlaying = NowPlayingFeature.State()
        var claudeUsage = ClaudeUsageReducer.State()
        var codexUsage = CodexUsageReducer.State()
        var moduleDemand = OnlyControlModuleDemand.none
        var airPodsLevels: [OnlyControlAirPodsBattery.Level] = []
    }

    enum Action {
        case task
        case refreshDashboard
        case refreshSingleSwitchType(SwitchType)
        case showControl
        case hideControl
        case updateItems([BarProvider], [ControlItemViewState], [SwitchBarVM])
        case updateItem(ControlItemViewState)
        case updateSecondaryInformation(id: String, subtitle: String?, copyable: Bool = false)
        case openSettings
        case dashboardAction(DashboardReducer.Action)
        case refreshAirPodsBattery
        case updateAirPodsBattery(isConnected: Bool, levels: [OnlyControlAirPodsBattery.Level])
        case selectedSectionChanged(SectionBar.Section)
        case availableSectionsChanged([SectionBar.Section])
        case systemMonitor(SystemMonitorReducer.Action)
        case layout(OnlyControlLayoutFeature.Action)
        case nowPlaying(NowPlayingFeature.Action)
        case claudeUsage(ClaudeUsageReducer.Action)
        case codexUsage(CodexUsageReducer.Action)
        case refreshCatalog
        case homeAssistantCatalogChanged
        case catalogInputLoaded(OnlyControlCatalogInput)
        case updateModuleDemand
    }

    enum CancelID { case homeAssistantCatalog }

    @Dependency(\.onlyControlClient) var client
    @Dependency(\.onlyControlModuleHost) var host
    @Dependency(\.date.now) var now

    var body: some ReducerOf<Self> {
        Scope(state: \.dashboard, action: \.dashboardAction) {
            DashboardReducer()
        }

        Scope(state: \.systemMonitor, action: \.systemMonitor) {
            SystemMonitorReducer()
        }

        Scope(state: \.layout, action: \.layout) { OnlyControlLayoutFeature() }
        Scope(state: \.nowPlaying, action: \.nowPlaying) { NowPlayingFeature() }
        Scope(state: \.claudeUsage, action: \.claudeUsage) { ClaudeUsageReducer() }
        Scope(state: \.codexUsage, action: \.codexUsage) { CodexUsageReducer() }

        Reduce { state, action in
            switch action {
                case .task:
                    return .merge(
                        .send(.layout(.task)),
                        homeAssistantCatalogListener(),
                        .onSwitchListChanged(perform: .refreshDashboard),
                        .singleItemChanged(perform: {.refreshSingleSwitchType($0)})
                    )

                case .refreshDashboard:
                    return refreshDashboard()

                case .refreshSingleSwitchType(let type):
                    guard state.switchList.first(where: { $0.switchType == type}) != nil else {
                        if type == .airPods {
                            return .send(.refreshAirPodsBattery)
                        }
                        return .none
                    }

                    let additionalEffect: EffectOf<Self> = type == .airPods ? .send(.refreshAirPodsBattery) : .none

                    return .merge(
                        .send(.refreshDashboard),
                        additionalEffect
                    )

                case .showControl:
                    state.blurRadius = 0
                    state.opacity = 1
                    state.isWindowVisible = true
                    let demand = updateModuleDemand(&state)
                    return .merge(
                        .send(.refreshDashboard),
                        .send(.refreshAirPodsBattery),
                        .send(.systemMonitor(.visibilityChanged(monitorVisibility(state)))),
                        demand
                    )

                case .hideControl:
                    state.blurRadius = 20
                    state.opacity = 0
                    state.isWindowVisible = false
                    // Editing never outlives the window, so the next opening starts in normal mode.
                    state.layout.isEditing = false
                    state.layout.searchQuery = ""
                    return .merge(
                        updateModuleDemand(&state),
                        .send(.systemMonitor(.visibilityChanged(false)))
                    )

                case let .selectedSectionChanged(section):
                    guard state.selectedSection != section else { return .none }
                    state.selectedSection = section
                    let demand = updateModuleDemand(&state)
                    return .merge(
                        .send(.systemMonitor(.visibilityChanged(monitorVisibility(state)))),
                        demand
                    )

                case let .availableSectionsChanged(sections):
                    state.availableSections = sections
                    guard !sections.contains(state.selectedSection) else { return .none }
                    let wasShowingMonitor = state.selectedSection == .systemMonitor
                    state.selectedSection = .controls
                    let demand = updateModuleDemand(&state)
                    return .merge(
                        wasShowingMonitor
                            ? .send(.systemMonitor(.visibilityChanged(monitorVisibility(state))))
                            : syncMonitorVisibility(state),
                        demand
                    )

                case let .updateItems(units, items, switches):
                    let items = items.sorted { $0.weight < $1.weight }
                    state.dashboard.items = IdentifiedArray(uniqueElements: items)
                    state.allUnits = units
                    state.switchList = switches
                    var informationRequests: [SecondaryInformationRequest] = []
                    for switchControl in switches where switchControl.switchType != .airPods {
                        informationRequests.append(
                            SecondaryInformationRequest(
                                id: switchControl.id,
                                provider: switchControl.switchOperator
                            )
                        )
                    }
                    let requests = informationRequests
                    return .merge(
                        .send(.refreshCatalog),
                        .run { send in
                            await Task.yield()
                            for request in requests {
                                let info = await request.provider.currentInfo()
                                let subtitle = ControlItemSecondaryInformation.subtitle(
                                    info: info,
                                    isAirPods: false
                                )
                                let address = await (request.provider as? TailscaleSwitch)?.copyableIPAddress
                                await send(.updateSecondaryInformation(id: request.id, subtitle: subtitle, copyable: address != nil && address == subtitle))
                            }
                        }
                    )

                case let .updateSecondaryInformation(id, subtitle, copyable):
                    state.dashboard.items[id: id]?.subtitle = subtitle
                    let isCopyable = copyable
                        && state.dashboard.items[id: id]?.status == true
                        && id == String(SwitchType.tailscale.legacyIdentifier)
                        && TailscaleConnection.validatedIPAddress(subtitle) != nil
                    state.dashboard.items[id: id]?.copyableSubtitle = isCopyable
                    return .none

                case let .updateItem(item):
                    state.dashboard.items[id: item.id] = item
                    return .none

                case let .dashboardAction(.delegate(.didTapItem(id))):
                    guard let control = state.allUnits.first(where: { $0.id == id }) else {
                        return .none
                    }
                    if let switchControl = control as? SwitchBarVM {
                        let switchType = switchControl.switchType
                        Task { @MainActor in
                            switchType.doSwitch()
                        }
                    } else if let shortcutControl = control as? ShortcutsBarVM {
                        shortcutControl.runShortCut()
                    } else if let evolutionControl = control as? EvolutionBarVM {
                        evolutionControl.doSwitch()
                    }
                    return .none

                case let .dashboardAction(.delegate(.copySubtitle(id))):
                    guard let item = state.dashboard.items[id: id], item.copyableSubtitle, item.status,
                          let subtitle = item.subtitle,
                          let control = state.switchList.first(where: { $0.id == id }),
                          control.switchType == .tailscale else { return .none }
                    let target = control.copyTarget
                    return .run { _ in await target.copy(subtitle) }

                case .openSettings:
                    Task { @MainActor in
                        SettingsWindow.shared.show()
                    }
                    return .none

                // Order now lives in the layout; the legacy weights are only read for migration.
                case .dashboardAction(.delegate(.orderChanged)):
                    return .none

                case .dashboardAction:
                    return .none

                case .systemMonitor, .nowPlaying, .claudeUsage, .codexUsage:
                    return .none

                case .refreshAirPodsBattery:
                    return .run { @MainActor send in
                        guard let airPodsSwitch = SwitchManager.shared.getSwitch(of: .airPods) as? AirPodsSwitch else {
                            await send(.updateAirPodsBattery(isConnected: false, levels: []))
                            return
                        }

                        let connected = await airPodsSwitch.currentStatus()
                        if connected {
                            let info = await airPodsSwitch.currentInfo()
                            await send(.updateAirPodsBattery(
                                isConnected: true,
                                levels: OnlyControlAirPodsBattery.parse(info)
                            ))
                        } else {
                            await send(.updateAirPodsBattery(isConnected: false, levels: []))
                        }
                    }

                case let .updateAirPodsBattery(isConnected, levels):
                    state.isAirPodsConnected = isConnected
                    state.airPodsLevels = levels
                    return .none

                case let .layout(layoutAction):
                    return reduceLayout(&state, layoutAction)

                case .refreshCatalog:
                    return refreshCatalog(state)

                case .homeAssistantCatalogChanged:
                    // Before the first catalog the controls are not loaded, and a missing layout would be
                    // migrated without them. That catalog reads Home Assistant anyway.
                    return state.layout.catalog.isEmpty ? .none : refreshCatalog(state)

                case let .catalogInputLoaded(input):
                    // The catalog change re-evaluates the demand in `.layout(.catalogUpdated)`.
                    return .send(.layout(.catalogUpdated(OnlyControlCatalogBuilder.build(input))))

                case .updateModuleDemand:
                    return modulesChanged(&state)
            }
        }
    }
}
