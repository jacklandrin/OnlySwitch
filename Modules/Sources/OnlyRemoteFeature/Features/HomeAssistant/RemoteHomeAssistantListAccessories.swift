import SwiftUI

struct RemoteHomeAssistantSearchField: View {
    @Binding var text: String

    var body: some View {
        RemoteSystemMonitorCardSurface(padding: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search Devices", text: $text)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .frame(minHeight: 44)
                if text.isEmpty == false {
                    Button("Clear text", systemImage: "xmark.circle.fill") { text = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 4)
        }
    }
}

struct RemoteHomeAssistantAreaHeader: View {
    let title: String?
    let isCollapsed: Bool
    /// A search shows everything, so there is nothing to collapse.
    let canCollapse: Bool
    let toggle: () -> Void

    var body: some View {
        if canCollapse {
            Button(action: toggle) { label }
                .buttonStyle(.plain)
                .accessibilityValue(Text(isCollapsed ? "Collapsed" : "Expanded"))
                .accessibilityAddTraits(.isHeader)
        } else {
            label.accessibilityAddTraits(.isHeader)
        }
    }

    private var label: some View {
        HStack(spacing: 8) {
            Group {
                if let title { Text(verbatim: title) } else { Text("Other Devices") }
            }
            .font(.title3.bold())
            .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if canCollapse {
                Image(systemName: "chevron.down")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 4)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// Above the list: why the shown values are old.
struct RemoteHomeAssistantNoticeCard: View {
    let notice: RemoteHomeAssistantPage.Notice

    var body: some View {
        RemoteSystemMonitorCardSurface {
            HStack(alignment: .top, spacing: 12) {
                if notice == .connecting {
                    ProgressView().accessibilityHidden(true)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(RemoteHomeAssistantStrings.key(for: notice)))
                        .font(.headline)
                    if let detail = RemoteHomeAssistantStrings.detailKey(for: notice) {
                        Text(LocalizedStringKey(detail))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Without Plus the devices are shown, and this says what a subscription adds.
struct RemoteHomeAssistantPlusCard: View {
    var body: some View {
        RemoteSystemMonitorCardSurface {
            HStack(alignment: .top, spacing: 12) {
                Text("Control the Home Assistant devices you chose in OnlySwitch on your Mac.")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RemotePlusBadge()
            }
        }
        .accessibilityElement(children: .combine)
    }
}
