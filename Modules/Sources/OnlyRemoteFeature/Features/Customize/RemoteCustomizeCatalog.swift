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

/// Live Controls, Sound Mixer and Brightness items, every status metric, both agents and the ticked Home Assistant devices.
struct RemoteCustomizeCatalog: Equatable, Sendable {
    static let empty = Self(items: [])

    var items: [RemoteCustomizeCatalogItem]
    /// Why the Home Assistant tab of the gallery is empty: a key of `RemoteHomeAssistantStrings`.
    var homeAssistantNoticeKey: String?

    init(items: [RemoteCustomizeCatalogItem]) {
        self.items = items
    }

    init(
        descriptors: [RemoteControlDescriptor],
        soundMixer: RemoteSoundMixerSnapshot?,
        brightness: RemoteBrightnessSnapshot?,
        offersBattery: Bool = false,
        homeAssistant: [RemoteHomeAssistantEntity] = [],
        homeAssistantNoticeKey: String? = nil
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
        items.append(.init(
            kind: .menuBarSpacing,
            title: String(localized: "Menu Bar Spacing"),
            icon: .systemSymbol("arrow.left.and.right.square")
        ))
        // Offered without live data: placing one starts System Monitor streaming or a usage fetch.
        items += SystemMonitorMetric.allCases.filter { $0 != .battery || offersBattery }.map {
            RemoteCustomizeCatalogItem(
                kind: .systemStatus($0),
                title: RemoteCustomizeStatusPresentation.title(for: $0),
                icon: .systemSymbol(RemoteCustomizeStatusPresentation.symbol(for: $0))
            )
        }
        items += RemoteCustomizeAgent.allCases.map {
            // The gallery shows the brand logo (`kind.brandImageName`); the symbol is the fallback.
            RemoteCustomizeCatalogItem(kind: .agentUsage($0), title: $0.title, icon: .systemSymbol("gauge.with.needle"))
        }
        // The symbol of the domain, not of the state, so that a switched lamp does not rebuild the gallery.
        items += homeAssistant.filter(\.isSelected).map {
            RemoteCustomizeCatalogItem(
                kind: .homeAssistant(entityID: $0.id),
                title: $0.name,
                icon: .systemSymbol(RemoteHomeAssistantEntityID.symbol(of: $0.id))
            )
        }
        self.items = items
        self.homeAssistantNoticeKey = homeAssistantNoticeKey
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
