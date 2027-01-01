import ComposableArchitecture
import Reorderable
import SwiftUI

/// The Customize page. Edits go to `RemoteCustomizeFeature`; operations are forwarded by the root.
struct RemoteCustomizeView: View {
    @Environment(\.remotePageBottomInset) private var bottomInset
    let store: StoreOf<RemoteCustomizeFeature>
    @Bindable var dashboard: StoreOf<DashboardFeature>
    let soundMixer: StoreOf<RemoteSoundMixerFeature>
    let brightness: StoreOf<RemoteBrightnessFeature>
    let menuBarSpacing: StoreOf<RemoteMenuBarSpacingFeature>
    let systemMonitor: StoreOf<RemoteSystemMonitorFeature>
    let codexUsage: StoreOf<RemoteCodexUsageFeature>
    let claudeUsage: StoreOf<RemoteClaudeUsageFeature>
    let homeAssistant: StoreOf<RemoteHomeAssistantFeature>
    let isEntitled: Bool
    let showsEditingHint: Bool
    let dismissEditingHint: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewportHeight: CGFloat = 0
    @State private var activeModule: RemoteCustomizeModule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if showsEditingHint { RemoteCustomizeEditingHint(onDismiss: dismissEditingHint) }
                content
            }
            .padding(16)
            .padding(.bottom, bottomInset)
            .frame(minHeight: viewportHeight, alignment: .top)
            .background {
                RemoteCustomizeBlankSpace(isEditing: store.isEditing) {
                    store.send(.backgroundTapped, animation: animation)
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                .onEnded { _ in store.send(.longPressRecognized, animation: animation) },
            including: store.canEdit && !store.isEditing ? .all : .subviews
        )
        .safeAreaInset(edge: .bottom) {
            if store.isEditing {
                RemoteCustomizeAddControlsButton(store: store)
            }
        }
        // A drag released in the page padding, over a hidden cell or over the Add Controls bar would otherwise never end.
        .reorderableForEachContainer(active: $activeModule) { store.send(.moveEnded) }
        .onChange(of: store.isEditing) { _, editing in
            if !editing { activeModule = nil }
        }
        .accessibilityActions {
            if store.canEdit {
                if store.isEditing {
                    Button("Done") { store.send(.backgroundTapped, animation: animation) }
                } else {
                    Button("Edit") { store.send(.longPressRecognized, animation: animation) }
                }
            }
        }
        .accessibilityAction(.escape) { store.send(.backgroundTapped, animation: animation) }
        .navigationTitle("Customize")
        .task { await store.send(.task).finish() }
        // Destructive controls ask for confirmation through the Controls tab's alert.
        .alert($dashboard.scope(state: \.alert, action: \.alert))
    }

    @ViewBuilder
    private var content: some View {
        if store.macID == nil {
            ContentUnavailableView(
                "No Mac Selected",
                systemImage: "desktopcomputer",
                description: Text("Select a paired Mac from the navigation bar.")
            )
            .frame(minHeight: 260)
        } else if store.storage == .notLoaded {
            ProgressView().frame(maxWidth: .infinity, minHeight: 260)
        } else {
            if store.storage == .unreadable { unreadableBanner }
            if store.saveFailed {
                Label("Couldn’t save your layout.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
            if store.modules.isEmpty, store.storage == .loaded {
                ContentUnavailableView {
                    Label("No Controls Yet", systemImage: "square.grid.2x2")
                } description: {
                    Text("Place switches, buttons and sliders from your other tabs here.")
                }
                .frame(minHeight: 260)
                .accessibilityElement(children: .combine)
                .accessibilityActions {
                    if store.isEditing {
                        Button("Done") { store.send(.backgroundTapped, animation: animation) }
                    } else {
                        Button("Edit") { store.send(.longPressRecognized, animation: animation) }
                    }
                }
                .accessibilityAction(.escape) { store.send(.backgroundTapped, animation: animation) }
            } else {
                RemoteCustomizeModuleGrid(
                        modules: store.modules,
                        isEditing: store.isEditing,
                        active: $activeModule,
                        onBlankTap: { store.send(.backgroundTapped, animation: animation) },
                        minimumCellSide: dynamicTypeSize.isAccessibilitySize ? 150 : 76,
                        send: { store.send($0) }
                    ) { module in
                        RemoteCustomizeModuleView(
                            module: module,
                            dashboard: dashboard,
                            soundMixer: soundMixer,
                            brightness: brightness,
                            menuBarSpacing: menuBarSpacing,
                            systemMonitor: systemMonitor,
                            codexUsage: codexUsage,
                            claudeUsage: claudeUsage,
                            homeAssistant: homeAssistant,
                            isEntitled: isEntitled,
                            isEditing: store.isEditing,
                            operate: { store.send(.moduleOperated($0)) },
                            edit: { store.send(.longPressRecognized, animation: animation) }
                        )
                    }
            }
        }
    }

    private var animation: Animation { reduceMotion ? .easeInOut(duration: 0.2) : .snappy }

    private var unreadableBanner: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text("Your saved layout can’t be read. Reset it to start over.")
                .font(.subheadline)
            Spacer(minLength: 8)
            Button("Reset Layout", role: .destructive) { store.send(.resetTapped) }
                .buttonStyle(.bordered)
        }
        .padding(14)
        .modifier(RemoteCustomizeModuleSurface())
    }
}
