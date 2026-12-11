import Foundation
import RemoteCore

struct RemoteCustomizeCatalogItem: Equatable, Identifiable, Sendable {
    let kind: RemoteCustomizeModuleKind
    let title: String
    let icon: RemoteControlDescriptor.Icon

    var id: String { kind.persistentID }

    var isShortcut: Bool {
        if case let .control(id) = kind { return id.kind == .shortcut }
        return false
    }
}

struct RemoteCustomizeGallerySection: Equatable, Identifiable, Sendable {
    let category: RemoteCustomizeModuleCategory
    let items: [RemoteCustomizeCatalogItem]
    var id: RemoteCustomizeModuleCategory { category }
}

/// Everything the gallery can offer, built from the live Controls, Sound Mixer and Brightness tabs.
struct RemoteCustomizeCatalog: Equatable, Sendable {
    static let empty = Self(items: [])

    var items: [RemoteCustomizeCatalogItem]

    init(items: [RemoteCustomizeCatalogItem]) {
        self.items = items
    }

    init(
        descriptors: [RemoteControlDescriptor],
        soundMixer: RemoteSoundMixerSnapshot?,
        brightness: RemoteBrightnessSnapshot?
    ) {
        var items = descriptors.map {
            RemoteCustomizeCatalogItem(kind: .control($0.id), title: $0.localizedTitle, icon: $0.icon)
        }
        items.append(.init(
            kind: .systemVolume,
            title: String(localized: "System Volume"),
            icon: .systemSymbol("speaker.wave.2.fill")
        ))
        if let soundMixer, soundMixer.isEnabled {
            items += soundMixer.apps.map {
                RemoteCustomizeCatalogItem(kind: .appVolume(appID: $0.id), title: $0.name, icon: .systemSymbol("app.badge"))
            }
        }
        if let brightness {
            items += brightness.displays.filter { $0.control != .unavailable }.map {
                RemoteCustomizeCatalogItem(
                    kind: .brightness(displayID: $0.id),
                    title: $0.name,
                    icon: .systemSymbol($0.control == .native ? "laptopcomputer" : "display")
                )
            }
        }
        self.items = items
    }

    /// Items not yet placed, matching the search, grouped in `RemoteCustomizeModuleCategory.allCases` order.
    func sections(excluding placedIDs: Set<String>, query: String) -> [RemoteCustomizeGallerySection] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidates = items.filter {
            placedIDs.contains($0.id) == false && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
        return RemoteCustomizeModuleCategory.allCases.compactMap { category in
            let matching = candidates.filter { $0.kind.category == category }
            return matching.isEmpty ? nil : .init(category: category, items: matching)
        }
    }
}
