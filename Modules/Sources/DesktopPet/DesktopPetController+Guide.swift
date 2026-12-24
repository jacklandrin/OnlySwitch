import AppKit
import SwiftUI

/// Guiding uses its own panel. The pet panel autosaves every frame change, so it stays where it is, out of sight.
extension DesktopPetController {
    @MainActor
    final class Guide {
        let panel: DesktopPetPanel
        var destination: CGRect
        var isReturning = false
        var spring: DesktopPetSpring?
        var link: CADisplayLink?

        init(panel: DesktopPetPanel, destination: CGRect) {
            self.panel = panel
            self.destination = destination
        }

        func stop() {
            spring = nil
            link?.invalidate()
            link = nil
        }
    }

    public var guideSize: CGSize { DesktopPetMetrics.canvasSize(for: pomodoroState) }

    /// Where the pet is, or is heading, for placing a bubble beside it.
    public var anchorFrame: CGRect { guide?.destination ?? petFrame(in: restingFrame) }

    public func beginGuide(at frame: CGRect) {
        guard isVisible else { return }
        startGuide(at: frame, animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    /// Lets clicks reach what is behind the pet until `endGuide`. The click-through guide takes its place, because a
    /// window whose `ignoresMouseEvents` was ever set also catches clicks where it is transparent.
    public func letMouseThrough() {
        guard isVisible, guide?.isReturning != false else { return }
        startGuide(at: petFrame(in: panel.frame), animated: false)
    }

    public func endGuide() {
        endGuide(animated: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    func startGuide(at frame: CGRect, animated: Bool) {
        if let guide, guide.destination == frame, !guide.isReturning { return }
        let guide = self.guide ?? makeGuide()
        self.guide = guide
        guide.isReturning = false
        move(guide, to: frame, animated: animated)
    }

    func endGuide(animated: Bool) {
        guard let guide, !guide.isReturning || !animated else { return }
        guide.isReturning = true
        move(guide, to: petFrame(in: panel.frame), animated: animated)
    }

    /// Removes the guide at once, for example when the pet is hidden.
    func removeGuide() {
        guard let guide else { return }
        guide.stop()
        guide.panel.orderOut(nil)
        self.guide = nil
        if isVisible { panel.orderFrontRegardless() }
    }

    /// Status expands to the pet's left and playback above it, so the pet is at the bottom right.
    private func petFrame(in frame: CGRect) -> CGRect {
        CGRect(origin: CGPoint(x: frame.maxX - guideSize.width, y: frame.minY), size: guideSize)
    }

    private func makeGuide() -> Guide {
        let start = petFrame(in: panel.frame)
        let guidePanel = DesktopPetPanel(
            contentRect: start, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        guidePanel.level = panel.level
        guidePanel.backgroundColor = .clear
        guidePanel.isOpaque = false
        guidePanel.hasShadow = false
        guidePanel.hidesOnDeactivate = false
        guidePanel.isReleasedWhenClosed = false
        guidePanel.ignoresMouseEvents = true
        guidePanel.collectionBehavior = panel.collectionBehavior
        guidePanel.contentView = NSHostingView(rootView: DesktopPetGuideView(
            presentation: presentation, playbackStore: playbackStore, activityStore: activityStore, needsStore: needsStore
        ))
        guidePanel.setFrame(start, display: true)
        if isVisible {
            guidePanel.orderFrontRegardless()
            panel.orderOut(nil)
        }
        return Guide(panel: guidePanel, destination: start)
    }

    private func move(_ guide: Guide, to frame: CGRect, animated: Bool) {
        guide.stop()
        guide.destination = frame
        guide.panel.setContentSize(frame.size)
        guard animated,
              let screen = NSScreen.screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main
        else {
            guide.panel.setFrame(frame, display: true)
            if guide.isReturning { removeGuide() }
            return
        }
        guide.spring = DesktopPetSpring(position: guide.panel.frame.origin, target: frame.origin, motion: .guide)
        let link = screen.displayLink(target: self, selector: #selector(stepGuide(_:)))
        link.add(to: .main, forMode: .common)
        guide.link = link
    }

    @objc private func stepGuide(_ link: CADisplayLink) {
        guard let guide, var spring = guide.spring else { return link.invalidate() }
        spring.step(by: min(link.targetTimestamp - link.timestamp, 1.0 / 30.0))
        guide.spring = spring
        guide.panel.setFrameOrigin(spring.position)
        guard spring.isSettled else { return }
        guide.stop()
        if guide.isReturning { removeGuide() }
    }
}
