import CoreGraphics

struct DockSoundWavePlacement: Equatable, Sendable {
    enum Edge: Equatable, Sendable { case bottom, left, right }

    let edge: Edge
    let frame: CGRect

    /// AX coordinates are relative to the primary screen's top left, even on secondary displays.
    /// The Dock can keep reporting its last visible list frame after it slides offscreen.
    static func resolve(axFrame: CGRect, screens: [CGRect], dockHit: @autoclosure () -> Bool) -> Self? {
        guard let top = screens.first?.maxY,
              axFrame.origin.x.isFinite, axFrame.origin.y.isFinite,
              axFrame.size.width.isFinite, axFrame.size.height.isFinite,
              axFrame.size.width > 0, axFrame.size.height > 0 else { return nil }

        let frame = CGRect(x: axFrame.minX, y: top - axFrame.maxY, width: axFrame.width, height: axFrame.height)
        let center = CGPoint(x: frame.midX, y: frame.midY)
        guard let screen = screens.first(where: { $0.contains(center) }), dockHit() else { return nil }

        // Magnification can extend either end past the display. Clip the length only,
        // rejecting a Dock that is still sliding across its screen edge.
        let clipped = frame.intersection(screen)
        let inset: CGFloat = 24
        if frame.width > frame.height {
            guard frame.minY >= screen.minY, frame.maxY <= screen.maxY,
                  frame.height < screen.height / 2, frame.minY - screen.minY <= inset else { return nil }
            return Self(edge: .bottom, frame: clipped)
        }
        guard frame.minX >= screen.minX, frame.maxX <= screen.maxX,
              frame.height > frame.width, frame.width < screen.width / 2 else { return nil }
        if frame.minX - screen.minX <= inset { return Self(edge: .left, frame: clipped) }
        if screen.maxX - frame.maxX <= inset { return Self(edge: .right, frame: clipped) }
        return nil
    }
}
