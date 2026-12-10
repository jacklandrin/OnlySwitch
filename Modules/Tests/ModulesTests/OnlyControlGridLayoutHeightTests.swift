#if os(macOS)
import AppKit
import SwiftUI
import Testing
@testable import OnlyControl

/// The grid must report the full height of its packed rows, including the extra row a large module spans,
/// so a surrounding ScrollView can scroll to the bottom of the last module.
@MainActor
struct OnlyControlGridLayoutHeightTests {
    private struct Probe: View {
        let spans: [OnlyControlGridSpan]
        var body: some View {
            OnlyControlGridLayout(columns: 8) {
                ForEach(Array(spans.enumerated()), id: \.offset) { _, span in
                    Color.gray.layoutValue(key: OnlyControlGridSpanKey.self, value: span)
                }
            }
        }
    }

    private func expectedHeight(rows: Int, width: CGFloat) -> CGFloat {
        let cell = (width - 12 * 7) / 8
        return CGFloat(rows) * cell + CGFloat(rows - 1) * 12
    }

    @Test func largeModuleInLastRowAddsItsSecondRow() {
        // Row 0: eight smalls. Row 1: wide, wide, large (2×2), small. The large spills into row 2.
        let spans = Array(repeating: OnlyControlModuleSize.small.span, count: 8)
            + [OnlyControlModuleSize.wide.span, OnlyControlModuleSize.wide.span,
               OnlyControlModuleSize.large.span, OnlyControlModuleSize.small.span]
        let host = NSHostingController(rootView: Probe(spans: spans))
        let size = host.sizeThatFits(in: CGSize(width: 752, height: CGFloat.greatestFiniteMagnitude))
        #expect(abs(size.height - expectedHeight(rows: 3, width: 752)) < 0.5, "height \(size.height)")
    }

    /// The Controls page header (clock, Pomodoro, AirPods) has a wide ideal width. The grid must still fit.
    @Test(arguments: [CGFloat(0), 900])
    func scrollViewContentReachesBottomWithWideSibling(siblingIdealWidth: CGFloat) {
        let spans = Array(repeating: OnlyControlModuleSize.small.span, count: 8)
            + [OnlyControlModuleSize.large.span, OnlyControlModuleSize.wide.span, OnlyControlModuleSize.wide.span]
        let root = ScrollView {
            VStack(spacing: 16) {
                Color.clear.frame(idealWidth: siblingIdealWidth, maxWidth: .infinity, minHeight: 100, maxHeight: 100)
                Probe(spans: spans)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(width: 800, height: 200)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let documentHeight = Self.firstScrollView(in: host)?.documentView?.frame.height ?? 0
        let expected = 100 + 16 + expectedHeight(rows: 3, width: 752) + 16
        #expect(abs(documentHeight - expected) < 1, "document \(documentHeight) expected \(expected)")
    }

    @Test func scrollViewContentReachesBottomOfLargeModule() {
        let spans = Array(repeating: OnlyControlModuleSize.small.span, count: 8)
            + [OnlyControlModuleSize.large.span, OnlyControlModuleSize.wide.span, OnlyControlModuleSize.wide.span]
        let root = ScrollView {
            VStack(spacing: 16) {
                Color.clear.frame(height: 100)
                Probe(spans: spans)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(width: 800, height: 200)
        let host = NSHostingView(rootView: root)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let scrollView = Self.firstScrollView(in: host)
        let documentHeight = scrollView?.documentView?.frame.height ?? 0
        let expected = 100 + 16 + expectedHeight(rows: 3, width: 752) + 16
        #expect(abs(documentHeight - expected) < 1, "document \(documentHeight) expected \(expected)")
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for subview in view.subviews {
            if let found = firstScrollView(in: subview) { return found }
        }
        return nil
    }
}
#endif
