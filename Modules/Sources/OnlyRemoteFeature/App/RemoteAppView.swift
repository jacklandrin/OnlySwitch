import ComposableArchitecture
import SwiftUI

struct RemoteAppView: View {
    @Bindable var store: StoreOf<RemoteAppFeature>
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let requiredStore = store.scope(
                state: \.requiredGlobalSettings,
                action: \.requiredGlobalSettings
            ) {
                NavigationStack { GlobalSettingsView(store: requiredStore) }
            } else {
                NavigationStack(path: $store.scope(state: \.path, action: \.path)) {
                    ZStack {
                        DashboardBackground()

                        RemotePageContainer(store: store)
                            .ignoresSafeArea(edges: .bottom)
                            .environment(\.remotePageBottomInset, pageBottomInset)

                        // Below the tab bar and its hint, so a revealed bar stays on top.
                        RemoteSkywalkOverlay(
                            store: store.scope(state: \.skywalk, action: \.skywalk), showsGuide: store.showsSkywalkGuide
                        )

                        if store.showsPageTabBarHint {
                            RemotePageTabBarHint { store.send(.pageTabBarHintDismissed) }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                                .transition(hintTransition)
                        }

                        RemotePageTabBarContainer(
                            isRevealed: store.isPageTabBarRevealed,
                            selection: store.selectedPage,
                            configuration: store.tabConfiguration,
                            onRevealChanged: { store.send(.pageTabBarRevealChanged($0)) },
                            onSelect: { page in
                                store.send(
                                    .pageTabBarItemTapped(page),
                                    animation: reduceMotion ? .easeInOut(duration: 0.2) : .snappy
                                )
                            },
                            onScrubBegan: { store.send(.pageTabBarScrubBegan) },
                            onScrubEnded: { store.send(.pageTabBarScrubEnded) },
                            onEdgeHovered: { store.send(.pageTabBarEdgeHovered) },
                            onPointerHoverChanged: { store.send(.pageTabBarPointerHoverChanged($0)) }
                        )
                    }
                    .animation(reduceMotion ? nil : .smooth, value: store.showsPageTabBarHint)
                        .toolbarBackground(.hidden, for: .navigationBar)
                        .navigationDestination(isPresented: aphroditeAppPresented) {
                            if let app = store.aphrodite.selectedApp {
                                RemoteAphroditeAppView(app: app)
                                    .background { DashboardBackground() }
                            }
                        }
                        .overlay {
                            if store.isLoading {
                                ProgressView("Loading Macs")
                                    .padding()
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .toolbarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Settings", systemImage: "gearshape") {
                                    store.send(.globalSettingsButtonTapped)
                                }
                                .labelStyle(.iconOnly)
                                .accessibilityHint("Opens app settings, help, and Mac pairing")
                            }
                            ToolbarItemGroup(placement: .topBarTrailing) {
                                MacPickerView(
                                    style: .toolbar,
                                    macs: Array(store.pairedMacs),
                                    selectedMacID: store.selectedMacID,
                                    select: { store.send(.macSelected($0)) }
                                )
                                if store.selectedPage == .controls || store.selectedPage == .systemMonitor {
                                    Button(
                                        store.selectedPage == .systemMonitor
                                            ? "Configure System Monitor"
                                            : "Configure Controls",
                                        systemImage: "slider.horizontal.3"
                                    ) {
                                        if store.selectedPage == .systemMonitor {
                                            store.send(.systemMonitor(.delegate(.openConfiguration)))
                                        } else {
                                            store.send(.controlsConfigurationButtonTapped)
                                        }
                                    }
                                    .labelStyle(.iconOnly)
                                    .disabled(store.selectedMacID == nil)
                                    .accessibilityHint(
                                        store.selectedPage == .systemMonitor
                                            ? "Choose and reorder System Monitor widgets"
                                            : "Choose controls shown on the dashboard"
                                    )
                                }
                                if store.selectedPage == .trackpad {
                                    Button("Trackpad Settings", systemImage: "slider.horizontal.3") {
                                        store.send(.trackpad(.settingsButtonTapped))
                                    }
                                    .labelStyle(.iconOnly)
                                    .accessibilityHint("Choose which trackpad gestures are on")
                                }
                            }
                        }
                } destination: { destinationStore in
                    switch destinationStore.case {
                    case let .globalSettings(settingsStore):
                        GlobalSettingsView(store: settingsStore)
                    case let .controlsConfiguration(settingsStore):
                        SettingsView(store: settingsStore)
                    case let .monitorConfiguration(configurationStore):
                        RemoteSystemMonitorConfigurationView(store: configurationStore)
                    }
                }
            }
        }
        .sheet(item: $store.scope(state: \.$controlsConfiguration, action: \.controlsConfiguration)) { configurationStore in
            NavigationStack {
                SettingsView(store: configurationStore)
            }
            .modifier(ConfigurationSheetPresentation())
        }
        .sheet(item: $store.scope(state: \.$monitorConfiguration, action: \.monitorConfiguration)) { configurationStore in
            NavigationStack {
                RemoteSystemMonitorConfigurationView(store: configurationStore)
            }
            .modifier(ConfigurationSheetPresentation())
        }
        .sheet(isPresented: trackpadSettingsPresented) {
            NavigationStack {
                RemoteTrackpadSettingsView(
                    store: store.scope(state: \.trackpad, action: \.trackpad),
                    plusAccessStore: plusAccessStore
                )
            }
            .modifier(ConfigurationSheetPresentation())
        }
        .sheet(isPresented: customizeGalleryPresented, onDismiss: { store.send(.customizeGalleryDidDismiss) }) {
            NavigationStack {
                RemoteCustomizeGalleryView(
                    store: store.scope(state: \.customize, action: \.customize),
                    isEntitled: store.plusAccess.canAccess
                )
            }
            .modifier(ConfigurationSheetPresentation())
        }
        .sheet(
            item: $store.scope(state: \.$paywall, action: \.paywall),
            onDismiss: { store.send(.skywalk(.paywallDidDismiss)) }
        ) { paywallStore in
            RemotePaywallView(store: paywallStore, feature: store.paywallFeature)
        }
        // On the root, because Settings is pushed inside it.
        .alert($store.scope(state: \.skywalk.$alert, action: \.skywalk.alert))
        .modifier(RemoteScreenshotDetailPresentation(store: store.scope(state: \.screenshots, action: \.screenshots)))
        .safeAreaInset(edge: .top, spacing: 0) {
            if let issue = store.rootIssue {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.title)
                            .font(.headline)
                        Text(issue.message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button("Retry") { store.send(.retryTapped) }
                        .buttonStyle(.bordered)
                        .disabled(store.isLoading || store.isPersisting)
                }
                .padding()
                .background(.regularMaterial)
            }
        }
        .task { await store.send(.task).finish() }
        .task { await store.send(.plusAccess(.task)).finish() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            store.send(.scenePhaseChanged(phase == .active))
            if phase == .active { store.send(.plusAccess(.refresh)) }
        }
    }

    private var pageBottomInset: CGFloat {
        RemotePageTabBar.contentBottomInset + (store.skywalk.isButtonShown ? RemoteSkywalkButton.reservedHeight : 0)
    }

    private var plusAccessStore: StoreOf<RemotePlusAccessFeature> {
        store.scope(state: \.plusAccess, action: \.plusAccess)
    }

    private var aphroditeAppPresented: Binding<Bool> {
        Binding(
            get: { store.selectedPage == .aphrodite && store.plusAccess.canAccess && store.aphrodite.selectedApp != nil },
            set: { if !$0 { store.send(.aphrodite(.selectApp(nil))) } }
        )
    }

    private var hintTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing))
    }

    private var customizeGalleryPresented: Binding<Bool> {
        Binding(
            get: { store.customize.isGalleryPresented },
            set: { if !$0 { store.send(.customize(.galleryDismissed)) } }
        )
    }

    private var trackpadSettingsPresented: Binding<Bool> {
        Binding(
            get: { store.trackpad.isSettingsPresented },
            set: { store.send(.trackpad(.settingsPresentationChanged($0))) }
        )
    }
}

private struct ConfigurationSheetPresentation: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
                .presentationBackground {
                    Color.clear
                        .glassEffect(.regular, in: .rect(cornerRadius: 32))
                }
        } else {
            content
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
                .presentationBackground(.regularMaterial)
        }
    }
}
