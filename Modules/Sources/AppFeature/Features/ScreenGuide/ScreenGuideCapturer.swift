import CoreGraphics
import Foundation
import ImageIO
import ScreenCaptureKit
import ScreenGuide
import UniformTypeIdentifiers

/// Takes one still image. Nothing is written to disk.
enum ScreenGuideCapturer {
    static let maxEdge: CGFloat = 1568
    static let quality = 0.8

    static func capture(_ context: ScreenGuideContext, scope: ScreenGuideScope) async throws -> ScreenGuideCapture {
        guard CGPreflightScreenCaptureAccess() else { throw ScreenGuideFailure.screenRecordingDenied }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let filter: SCContentFilter
            let frame: CGRect
            switch scope {
            case .window:
                guard let window = content.windows.first(where: {
                    $0.windowID == context.windowID && $0.owningApplication?.processID == context.pid
                }) else { throw ScreenGuideFailure.captureFailed }
                filter = SCContentFilter(desktopIndependentWindow: window)
                frame = window.frame
            case .display:
                guard let display = content.displays.first(where: { $0.displayID == context.displayID })
                else { throw ScreenGuideFailure.captureFailed }
                let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
                frame = display.frame
            }
            let size = ScreenGuideGeometry.pixelSize(
                points: frame.size, scale: CGFloat(filter.pointPixelScale), maxEdge: maxEdge
            )
            let configuration = SCStreamConfiguration()
            configuration.width = Int(size.width)
            configuration.height = Int(size.height)
            configuration.showsCursor = false
            // A shadow would shift every coordinate the model returns.
            configuration.ignoreShadowsSingleWindow = true
            // So would a window clipped at the screen edge, because `frame` covers all of it.
            configuration.ignoreGlobalClipSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            guard let jpeg = encode(image) else { throw ScreenGuideFailure.captureFailed }
            return ScreenGuideCapture(jpeg: jpeg, frame: frame)
        } catch let error as CancellationError {
            throw error
        } catch {
            throw error as? ScreenGuideFailure ?? .captureFailed
        }
    }

    private static func encode(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
