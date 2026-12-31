#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

public struct MenuBarSpacingView: View {
    let store: StoreOf<MenuBarSpacingFeature>
    @State private var hostID = UUID()
    /// Several hosts share the store; only the one that was clicked shows the sheet.
    @State private var presentsSheet = false
    private let compact: Bool
    private let managesScrolling: Bool
    private let permissionHintKey: String?
    private let appIcon: @MainActor (String) -> Image?

    /// - Parameters:
    ///   - permissionHintKey: names the System Settings pane of the running macOS version.
    ///   - appIcon: icon for a bundle identifier; looking it up is an app effect.
    public init(
        store: StoreOf<MenuBarSpacingFeature>,
        compact: Bool = false,
        managesScrolling: Bool = true,
        permissionHintKey: String? = nil,
        appIcon: @escaping @MainActor (String) -> Image? = { _ in nil }
    ) {
        self.store = store
        self.compact = compact
        self.managesScrolling = managesScrolling
        self.permissionHintKey = permissionHintKey
        self.appIcon = appIcon
    }

    public var body: some View {
        WithPerceptionTracking {
            Group {
                if managesScrolling { ScrollView { content } }
                else { content }
            }
            .onAppear { store.send(.appeared(hostID: hostID)) }
            .onDisappear { store.send(.disappeared(hostID: hostID)) }
            .onChange(of: store.isConfirming) { _, isConfirming in
                if isConfirming == false { presentsSheet = false }
            }
            .sheet(isPresented: Binding(
                get: { presentsSheet && store.isConfirming },
                set: { presented in
                    guard presented == false else { return }
                    presentsSheet = false
                    store.send(.confirmationDismissed)
                }
            )) {
                MenuBarSpacingApplySheet(store: store, appIcon: appIcon)
            }
        }
    }

    private var content: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: compact ? 12 : 18) {
                header
                spacingCard
                MenuBarSpacingAppsSection(
                    store: store, compact: compact, permissionHintKey: permissionHintKey, appIcon: appIcon
                ) {
                    presentsSheet = store.canApply
                    store.send(.applyTapped)
                }
                if store.ownAppIsPending { relaunchCard }
                MenuBarSpacingNotice(
                    key: "System icons change after you log out and log in again.", symbol: "info.circle"
                )
            }
            .padding(compact ? 15 : 24)
            .frame(maxWidth: 700, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var header: some View {
        HStack {
            Label("Menu Bar Spacing".localized(), systemImage: "arrow.left.and.right.square")
                .font(compact ? .headline : .title2.bold())
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if store.isScanning { ProgressView().controlSize(.small) }
            Button("Refresh".localized(), systemImage: "arrow.clockwise") { store.send(.refresh) }
                .labelStyle(.iconOnly)
                .help("Refresh".localized())
                .disabled(store.isScanning)
        }
    }

    private var spacingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Preview".localized()).font(.caption).foregroundStyle(.secondary)
            MenuBarSpacingPreview(spacing: store.spacing)
            HStack(alignment: .firstTextBaseline) {
                Text("Spacing".localized()).font(.headline)
                Spacer(minLength: 8)
                Text(points).font(.headline).monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            slider
            MenuBarSpacingScale()
            Button("Reset to Default".localized(), systemImage: "arrow.uturn.backward") { store.send(.resetTapped) }
                .disabled(store.canReset == false)
            Text("Applies to apps opened from now on. Running apps keep their old spacing until they are reopened."
                .localized())
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if store.saveFailed { MenuBarSpacingNotice(key: "Could not save the spacing. Try again.") }
        }
        .padding(compact ? 12 : 16)
        .modifier(MenuBarSpacingSurface())
    }

    private var points: String {
        String(format: "%lld points".localized(), store.spacing)
    }

    private var slider: some View {
        Slider(
            value: Binding(
                get: { Double(store.spacing) },
                set: { store.send(.spacingChanged($0)) }
            ),
            in: Double(MenuBarSpacingLimits.range.lowerBound)...Double(MenuBarSpacingLimits.range.upperBound),
            step: 1
        ) {
            Text("Spacing".localized())
        } onEditingChanged: { isEditing in
            if isEditing == false { store.send(.spacingCommitted) }
        }
        .labelsHidden()
        .disabled(store.isApplying)
        .accessibilityValue(Text(points))
    }

    private var relaunchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            MenuBarSpacingNotice(
                key: "OnlySwitch needs a relaunch to use this spacing itself.", symbol: "arrow.triangle.2.circlepath"
            )
            MenuBarSpacingButtonRow {
                if store.isConfirmingRelaunch {
                    Button("Relaunch OnlySwitch".localized()) { store.send(.relaunchConfirmed) }
                        .buttonStyle(.borderedProminent)
                    Button("Cancel".localized()) { store.send(.confirmationDismissed) }
                } else {
                    Button("Relaunch OnlySwitch".localized() + "…") { store.send(.relaunchTapped) }
                }
            }
            .disabled(store.isApplying)
            if store.relaunchFailed { MenuBarSpacingNotice(key: "OnlySwitch could not relaunch.") }
        }
        .padding(compact ? 12 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(MenuBarSpacingSurface())
    }
}

/// Names the ends of the slider and the system's own value.
private struct MenuBarSpacingScale: View {
    var body: some View {
        GeometryReader { proxy in
            let fraction = CGFloat(MenuBarSpacingLimits.defaultValue) / CGFloat(MenuBarSpacingLimits.range.upperBound)
            ZStack {
                Text("Narrow".localized()).frame(maxWidth: .infinity, alignment: .leading)
                Text("Default".localized())
                    .position(x: proxy.size.width * fraction, y: proxy.size.height / 2)
                Text("Wide".localized()).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .lineLimit(1)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(height: 13)
        .accessibilityHidden(true)
    }
}
#endif
