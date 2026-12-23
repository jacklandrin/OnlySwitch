import CoreGraphics
import Foundation

/// Turns a model's hint into a highlight rectangle, or nil when the location is not trustworthy.
enum ScreenGuideTargetResolver {
    private static let interactiveRoles: Set<String> = [
        "button", "checkbox", "radiobutton", "popupbutton", "menubutton", "menuitem", "textfield", "textarea",
        "combobox", "slider", "link", "disclosuretriangle", "tab", "incrementor", "colorwell",
    ]

    static func highlight(
        for hint: ScreenGuideTargetHint, elements: [ScreenGuideElement], captured: CGRect, current: CGRect
    ) -> CGRect? {
        let box = hint.box.flatMap(ScreenGuideGeometry.usableBox)
            .map { ScreenGuideGeometry.rect(for: $0, in: captured) }
            .flatMap { ScreenGuideGeometry.rebased($0, from: captured, to: current) }
        let visible = elements.filter { !$0.frame.isEmpty && $0.frame.intersects(current) }
        let found = match(hint, in: visible, near: box)?.frame ?? (hint.isConfident ? box : nil)
        guard let result = found?.intersection(current), !result.isEmpty else { return nil }
        return result
    }

    private static func match(
        _ hint: ScreenGuideTargetHint, in elements: [ScreenGuideElement], near box: CGRect?
    ) -> ScreenGuideElement? {
        let label = normalized(hint.label)
        guard !label.isEmpty else { return nil }
        var hits = elements.filter { $0.labels.contains { normalized($0) == label } }
        // Each rule only narrows: it is skipped when it would leave nothing.
        func narrow(_ isIncluded: (ScreenGuideElement) -> Bool) {
            let kept = hits.filter(isIncluded)
            if hits.count > 1, !kept.isEmpty { hits = kept }
        }
        if let role = hint.role.map(normalizedRole) { narrow { normalizedRole($0.role) == role } }
        narrow { interactiveRoles.contains(normalizedRole($0.role)) }
        if let box { narrow { $0.frame.intersects(box) } }
        return hits.count == 1 ? hits[0] : nil
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "…", with: "")
            .replacingOccurrences(of: "...", with: "")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func normalizedRole(_ role: String) -> String {
        let compact = role.lowercased().filter(\.isLetter)
        return compact.hasPrefix("ax") ? String(compact.dropFirst(2)) : compact
    }
}
