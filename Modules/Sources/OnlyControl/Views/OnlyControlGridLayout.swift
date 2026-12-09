import SwiftUI

/// Places each child where `OnlyControlGridPacker` puts it. Pure and deterministic for a given set of spans.
struct OnlyControlGridLayout: Layout {
    var columns: Int
    var spacing: CGFloat = 12

    private func side(for width: CGFloat) -> CGFloat {
        let count = CGFloat(max(columns, 1))
        return max((width - spacing * (count - 1)) / count, 1)
    }

    private func pack(_ subviews: Subviews) -> OnlyControlGridPacker.Result {
        OnlyControlGridPacker.pack(subviews.map { $0[OnlyControlGridSpanKey.self] }, columns: columns)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 752
        let rows = CGFloat(pack(subviews).rowCount)
        let cell = side(for: width)
        return CGSize(width: width, height: rows == 0 ? 0 : rows * cell + (rows - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cell = side(for: bounds.width)
        for (subview, placement) in zip(subviews, pack(subviews).placements) {
            let spanColumns = CGFloat(placement.span.columns)
            let spanRows = CGFloat(placement.span.rows)
            let size = ProposedViewSize(
                width: spanColumns * cell + (spanColumns - 1) * spacing,
                height: spanRows * cell + (spanRows - 1) * spacing
            )
            let origin = CGPoint(
                x: bounds.minX + CGFloat(placement.column) * (cell + spacing),
                y: bounds.minY + CGFloat(placement.row) * (cell + spacing)
            )
            subview.place(at: origin, anchor: .topLeading, proposal: size)
        }
    }
}
