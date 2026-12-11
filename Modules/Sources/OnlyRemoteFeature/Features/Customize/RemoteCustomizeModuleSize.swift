struct RemoteCustomizeGridSpan: Equatable, Hashable, Sendable {
    let columns: Int
    let rows: Int
}

/// Persisted raw values; never rename.
enum RemoteCustomizeModuleSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small, wide, banner

    var span: RemoteCustomizeGridSpan {
        switch self {
        case .small: .init(columns: 1, rows: 1)
        case .wide: .init(columns: 2, rows: 1)
        // Wider than any grid; the packer clamps it to the full row.
        case .banner: .init(columns: RemoteCustomizeGridPacker.maximumColumns, rows: 1)
        }
    }
}
