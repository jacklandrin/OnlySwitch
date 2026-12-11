import Foundation

extension RemoteCustomizeCatalog {
    /// Keep source order while applying placement and search filters within one gallery tab.
    func items(
        in category: RemoteCustomizeGalleryCategory,
        excluding placedIDs: Set<String>,
        query: String
    ) -> [RemoteCustomizeCatalogItem] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter {
            category.contains($0.kind) && placedIDs.contains($0.id) == false
                && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query))
        }
    }
}
