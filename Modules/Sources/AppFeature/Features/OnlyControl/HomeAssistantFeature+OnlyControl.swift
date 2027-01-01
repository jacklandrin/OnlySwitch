import HomeAssistant
import OnlyControl

extension HomeAssistantFeature.State {
    /// The Home Assistant part of the Only Control catalog, `nil` without a server.
    ///
    /// First the ticked entities that Home Assistant has, in the order of the tab. Then the other placed ones in
    /// their order, not offered: unticked, or not (yet) known. Invalid ids are skipped. Titles come from `home`,
    /// because the states and names in the sections can be old.
    func onlyControlItems(placedIDs: [String]) -> [OnlyControlCatalogInput.HomeAssistantItem]? {
        guard server != nil else { return nil }
        var seen = Set<HomeAssistantEntityID>()
        func item(_ id: HomeAssistantEntityID, isOffered: Bool) -> OnlyControlCatalogInput.HomeAssistantItem? {
            guard seen.insert(id).inserted else { return nil }
            return .init(
                entityID: id.rawValue, title: home.entities[id]?.name ?? id.readableName,
                symbolName: id.symbolName, isOffered: isOffered
            )
        }
        // `tabSections` lists exactly the ticked entities that Home Assistant has.
        let ticked = tabSections.flatMap(\.groups).flatMap(\.entities).compactMap { item($0.id, isOffered: true) }
        return ticked + placedIDs.compactMap(HomeAssistantEntityID.init).compactMap { item($0, isOffered: false) }
    }
}
