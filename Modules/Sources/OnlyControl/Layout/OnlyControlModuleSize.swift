public struct OnlyControlGridSpan: Equatable, Hashable, Sendable {
    public let columns: Int
    public let rows: Int
    public init(columns: Int, rows: Int) { self.columns = columns; self.rows = rows }
}

/// Persisted raw values; never rename.
public enum OnlyControlModuleSize: String, Codable, CaseIterable, Hashable, Sendable {
    case small, wide, large, banner

    public var span: OnlyControlGridSpan {
        switch self {
        case .small: .init(columns: 1, rows: 1)
        case .wide: .init(columns: 2, rows: 1)
        case .large: .init(columns: 2, rows: 2)
        case .banner: .init(columns: 4, rows: 1)
        }
    }

    /// Localization key of the size's menu title.
    public var titleKey: String {
        switch self {
        case .small: "Small"
        case .wide: "Wide"
        case .large: "Large"
        case .banner: "Full Width"
        }
    }
}
