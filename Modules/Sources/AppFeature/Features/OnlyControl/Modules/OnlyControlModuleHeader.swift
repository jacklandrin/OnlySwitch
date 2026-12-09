import AppKit
import Extensions
import OnlyControl
import SwiftUI

/// Title row of a summary module. The chevron opens the module's full tab.
struct OnlyControlModuleHeader: View {
    let entry: OnlyControlCatalogEntry
    var showsDetails = true
    let onShowDetails: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            icon
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(entry.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Spacer(minLength: 0)
            if showsDetails {
                Button("Show Details".localized(), systemImage: "chevron.right", action: onShowDetails)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .help("Show Details".localized())
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let data = entry.iconData, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
        } else if let assetName = entry.assetName {
            Image(assetName).renderingMode(.template).resizable().scaledToFit().foregroundStyle(.secondary)
        } else if let symbol = entry.symbolName {
            Image(systemName: symbol).foregroundStyle(.secondary)
        }
    }
}
