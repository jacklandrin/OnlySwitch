import Foundation

/// Which way the page content slides when the selected page changes.
enum RemotePageTransitionDirection: Equatable, Sendable {
    case forward
    case backward

    /// Forward when `to` comes after `from` in the tab order.
    static func between(_ from: RemoteAppPage, _ to: RemoteAppPage, in pages: [RemoteAppPage]) -> Self {
        let order = pages.contains(from) && pages.contains(to) ? pages : RemoteAppPage.allCases.map { $0 }
        guard let fromIndex = order.firstIndex(of: from),
              let toIndex = order.firstIndex(of: to) else { return .forward }
        return toIndex > fromIndex ? .forward : .backward
    }
}
