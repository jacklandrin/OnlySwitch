#if os(macOS)
import ComposableArchitecture
import Extensions
import SwiftUI

/// The checklist the user confirms before any app is asked to quit.
public struct MenuBarSpacingApplySheet: View {
    let store: StoreOf<MenuBarSpacingFeature>
    private let appIcon: @MainActor (String) -> Image?
    private let rowHeightEstimate: CGFloat = 44

    public init(
        store: StoreOf<MenuBarSpacingFeature>,
        appIcon: @escaping @MainActor (String) -> Image? = { _ in nil }
    ) {
        self.store = store
        self.appIcon = appIcon
    }

    public var body: some View {
        WithPerceptionTracking {
            VStack(alignment: .leading, spacing: 12) {
                Text("Quit and reopen these apps?".localized())
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text("OnlySwitch asks each app to quit and opens it again. Apps with unsaved changes may ask you first."
                    .localized())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if store.owners.apps.contains(where: \.needsCare) {
                    MenuBarSpacingNotice(
                        key: "Connections, downloads, recordings and running tasks in these apps will stop."
                    )
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.owners.apps) { app in
                            row(app)
                            if app.id != store.owners.apps.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 10)
                }
                .frame(height: min(CGFloat(store.owners.apps.count) * rowHeightEstimate + 8, 260))
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
                MenuBarSpacingButtonRow {
                    Button("Cancel".localized(), role: .cancel) { store.send(.confirmationDismissed) }
                        .keyboardShortcut(.cancelAction)
                    Button("Quit and Reopen".localized()) { store.send(.applyConfirmed) }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.selection.isEmpty)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(16)
            .frame(width: 300)
        }
    }

    private func row(_ app: MenuBarSpacingApp) -> some View {
        WithPerceptionTracking {
            Toggle(isOn: Binding(
                get: { store.selection.contains(app.id) },
                set: { _ in store.send(.selectionToggled(id: app.id)) }
            )) {
                HStack(alignment: .top, spacing: 8) {
                    MenuBarSpacingAppIcon(image: appIcon(app.bundleID))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.name).lineLimit(1)
                        if app.hasDockIcon {
                            MenuBarSpacingNotice(key: "Has a Dock icon. Save your work first.")
                        } else if app.needsCare {
                            MenuBarSpacingNotice(key: "May be running tasks or connections.")
                        }
                        if app.isPending == false {
                            MenuBarSpacingNotice(key: "Already uses this spacing", symbol: "checkmark.circle")
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .toggleStyle(.checkbox)
            .padding(.vertical, 8)
        }
    }
}
#endif
