import SwiftUI

/// Carries a module's grid span to `OnlyControlGridLayout`.
struct OnlyControlGridSpanKey: LayoutValueKey {
    static let defaultValue = OnlyControlGridSpan(columns: 1, rows: 1)
}
