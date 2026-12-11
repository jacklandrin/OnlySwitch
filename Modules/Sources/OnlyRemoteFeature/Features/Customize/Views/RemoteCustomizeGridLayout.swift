import SwiftUI

/// Carries a module's span to `RemoteCustomizeGridLayout`.
struct RemoteCustomizeGridSpanKey: LayoutValueKey {
    static let defaultValue = RemoteCustomizeGridSpan(columns: 1, rows: 1)
}

/// Places each child where `RemoteCustomizeGridPacker` puts it; the column count follows the width.
struct RemoteCustomizeGridLayout: Layout {
    var minimumCellSide: CGFloat
    var spacing: CGFloat = RemoteCustomizeGridPacker.spacing

    private func metrics(width: CGFloat) -> (columns: Int, cell: CGFloat) {
        let columns = RemoteCustomizeGridPacker.columns(forWidth: width, minimumCellSide: minimumCellSide, spacing: spacing)
        let count = CGFloat(columns)
        return (columns, max((width - spacing * (count - 1)) / count, 1))
    }

    private func pack(_ subviews: Subviews, columns: Int) -> RemoteCustomizeGridPacker.Result {
        RemoteCustomizeGridPacker.pack(subviews.map { $0[RemoteCustomizeGridSpanKey.self] }, columns: columns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360
        let (columns, cell) = metrics(width: width)
        let rows = CGFloat(pack(subviews, columns: columns).rowCount)
        return CGSize(width: width, height: rows == 0 ? 0 : rows * cell + (rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (columns, cell) = metrics(width: bounds.width)
        for (subview, placement) in zip(subviews, pack(subviews, columns: columns).placements) {
            let spanColumns = CGFloat(placement.span.columns)
            let spanRows = CGFloat(placement.span.rows)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(placement.column) * (cell + spacing),
                    y: bounds.minY + CGFloat(placement.row) * (cell + spacing)
                ),
                anchor: .topLeading,
                proposal: ProposedViewSize(
                    width: spanColumns * cell + (spanColumns - 1) * spacing,
                    height: spanRows * cell + (spanRows - 1) * spacing
                )
            )
        }
    }
}
