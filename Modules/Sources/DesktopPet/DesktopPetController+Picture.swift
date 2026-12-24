import AppKit
import DesktopPetSkinKit
import SwiftUI
import WebKit

public extension DesktopPetController {
    /// The pet alone on white, in the look the user chose: no badge, bubble, song or timer. Nil while it is hidden.
    func picture() async -> CGImage? {
        guard isVisible else { return nil }
        guard presentation.skin != nil else { return Self.builtInPicture() }
        guard let view = [panel.contentView, guide?.panel.contentView].lazy.compactMap({ $0.flatMap(Self.webView) }).first
        else { return nil }
        let configuration = WKSnapshotConfiguration()
        configuration.afterScreenUpdates = false
        configuration.snapshotWidth = NSNumber(value: Double(DesktopPetMetrics.artworkSize.width * Self.pictureScale))
        guard let image = try? await view.takeSnapshot(configuration: configuration) else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap(Self.onWhite)
    }

    private static var pictureScale: CGFloat { 3 }

    internal static func builtInPicture() -> CGImage? {
        let renderer = ImageRenderer(
            content: DesktopPetArtwork(
                motion: .still, pomodoroPhase: nil, isControlPresented: false, isDragging: false, reduceMotion: true
            )
            .frame(width: DesktopPetMetrics.artworkSize.width, height: DesktopPetMetrics.artworkSize.height)
        )
        renderer.scale = pictureScale
        return renderer.cgImage.flatMap(onWhite)
    }

    /// A JPEG has no transparency, and what was transparent would turn black.
    private static func onWhite(_ image: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        return context.makeImage()
    }

    private static func webView(in view: NSView) -> WKWebView? {
        (view as? WKWebView) ?? view.subviews.lazy.compactMap(webView).first
    }
}
