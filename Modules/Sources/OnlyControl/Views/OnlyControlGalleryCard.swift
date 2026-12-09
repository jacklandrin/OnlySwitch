import AppKit
import Extensions
import SwiftUI

/// A 86 x 86 card for one addable module. The whole card adds it.
struct OnlyControlGalleryCard: View {
    let entry: OnlyControlCatalogEntry
    let onAdd: () -> Void

    var body: some View {
        Button(action: onAdd) {
            VStack(spacing: 4) {
                OnlyControlEntryIcon(entry: entry)
                    .frame(width: 28, height: 28)
                Text(entry.title)
                    .font(.caption).lineLimit(2).multilineTextAlignment(.center)
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
            .padding(6)
            .frame(width: 86, height: 86)
            .background(.quaternary, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Add".localized() + " " + entry.title)
    }
}
