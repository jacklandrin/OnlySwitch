import AppKit
import SwiftUI

/// Icon of a catalog entry: PNG data first, then a brand logo asset, then its SF Symbol, then a generic glyph.
public struct OnlyControlEntryIcon: View {
    let entry: OnlyControlCatalogEntry

    public init(entry: OnlyControlCatalogEntry) {
        self.entry = entry
    }

    public var body: some View {
        Group {
            if let data = entry.iconData, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().renderingMode(isTemplate ? .template : .original).scaledToFit()
            } else if let assetName = entry.assetName {
                Image(assetName).renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName: entry.symbolName ?? "square.grid.2x2").resizable().scaledToFit()
            }
        }
        .foregroundStyle(.primary)
        .accessibilityHidden(true)
    }

    /// Shortcut artwork keeps its own colors; other icons follow the foreground style.
    private var isTemplate: Bool {
        if case let .control(ref) = entry.kind, ref.unit == .shortcut { return false }
        return entry.kind.category != .sound
    }
}
