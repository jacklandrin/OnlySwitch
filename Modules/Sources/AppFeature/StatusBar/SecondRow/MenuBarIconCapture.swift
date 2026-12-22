import AppKit
import ApplicationServices
import ScreenCaptureKit

/// Returns only verified item images. Callers keep the application icon for every missing entry.
actor MenuBarIconCapture {
    struct Source: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let layer: Int
        let frame: CGRect

        static func independent(_ sources: [Self], pid: pid_t, icon: CGRect, bound: CGWindowID?) -> Self? {
            guard validSize(icon) else { return nil }
            let matches = sources.filter { source in
                guard source.pid == pid, source.layer == 25, source.frame.size == icon.size else { return false }
                // A spacer moves the original window offscreen. Never infer a new window ID there.
                if let bound { return source.id == bound }
                return source.frame == icon
            }
            return matches.count == 1 ? matches.first : nil
        }
    }

    private struct Sample: Sendable {
        let item: MenuBarRowItem
        let image: CGImage
        let window: CGWindowID?
    }

    private var bindings: [MenuBarRowItem: CGWindowID] = [:]
    private var generation = UUID()
    private var workingLayer: CGWindowID?
    private var stop: (() -> Void)?

    func reset() {
        generation = UUID()
        stop?()
        stop = nil
        bindings.removeAll()
        workingLayer = nil
    }

    func snapshot(_ items: [MenuBarRowItem]) async -> [MenuBarRowItem: CGImage] {
        reset()
        return await collect(items, refreshing: false)
    }

    func refresh(_ items: [MenuBarRowItem]) async -> [MenuBarRowItem: CGImage] {
        // A shared menu bar no longer contains hidden items. Their old frames may belong to other apps.
        guard !bindings.isEmpty, stop == nil else { return [:] }
        return await collect(items.filter { bindings[$0] != nil }, refreshing: true)
    }

    private func collect(_ items: [MenuBarRowItem], refreshing: Bool) async -> [MenuBarRowItem: CGImage] {
        guard !items.isEmpty, !Task.isCancelled, authorized else { return [:] }
        let id = UUID()
        generation = id
        let (stream, continuation) = AsyncStream<Sample>.makeStream()
        // An SCK completion may outlive the budget. End the consumer independently
        // and never let a late callback publish pixels into another collapse.
        let producer = Task {
            defer { continuation.finish() }
            await produce(Array(items.prefix(32)), refreshing: refreshing, id: id, into: continuation)
        }
        // The timer must be able to cancel the worker during synchronous AX enumeration.
        let timeout = Task.detached {
            do {
                try await Task.sleep(for: .milliseconds(refreshing ? 700 : 1200))
            } catch { return }
            continuation.finish()
            producer.cancel()
        }
        stop = {
            producer.cancel()
            timeout.cancel()
            continuation.finish()
        }
        var result = [MenuBarRowItem: CGImage]()
        await withTaskCancellationHandler {
            for await sample in stream {
                guard generation == id, !Task.isCancelled else { break }
                result[sample.item] = sample.image
                if let window = sample.window { bindings[sample.item] = window }
            }
        } onCancel: {
            producer.cancel()
            continuation.finish()
        }
        guard generation == id else { return [:] }
        stop?()
        stop = nil
        guard authorized else {
            reset()
            return [:]
        }
        // Closing the panel cancels refresh, but reopening still needs the
        // window IDs established when this section was collapsed.
        if Task.isCancelled {
            if !refreshing { reset() }
            return [:]
        }
        return result
    }

    private var authorized: Bool { CGPreflightScreenCaptureAccess() && AXIsProcessTrusted() }

    private func produce(
        _ items: [MenuBarRowItem], refreshing: Bool, id: UUID, into output: AsyncStream<Sample>.Continuation
    ) async {
        guard generation == id, !Task.isCancelled, authorized,
              let content = try? await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false
              ) else { return }
        let windows = content.windows.filter { $0.windowLayer == 25 }
        let sources = windows.compactMap { window -> Source? in
            guard let owner = window.owningApplication else { return nil }
            return Source(id: window.windowID, pid: owner.processID, layer: window.windowLayer, frame: window.frame)
        }
        for item in items {
            guard generation == id, !Task.isCancelled, authorized else { return }
            // System glyphs are monochrome; the panel draws a symbol instead.
            guard !item.isSystem, let icon = item.captureFrame, Self.validSize(icon),
                  MenuBarRowProcess.valid(item), CGDisplayIsActive(item.display) != 0,
                  let display = content.displays.first(where: { $0.displayID == item.display }),
                  display.frame.contains(icon) else { continue }
            let sample: Sample?
            if #available(macOS 27, *) {
                guard !refreshing else { return }
                sample = await shared(item, icon: icon, display: display, windows: content.windows)
            } else {
                let bound = bindings[item]
                guard !refreshing || bound != nil,
                      let source = Source.independent(sources, pid: item.pid, icon: icon, bound: bound),
                      let window = windows.first(where: { $0.windowID == source.id }) else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                guard let image = await capture(filter, size: icon.size, crop: nil) else { continue }
                sample = Sample(item: item, image: image, window: source.id)
            }
            guard generation == id, !Task.isCancelled, authorized else { return }
            if let sample, MenuBarRowProcess.valid(item), CGDisplayBounds(item.display) == display.frame {
                output.yield(sample)
            }
        }
    }

    @available(macOS 27, *)
    private func shared(_ item: MenuBarRowItem, icon: CGRect, display: SCDisplay, windows: [SCWindow]) async -> Sample? {
        guard let agent = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first,
              let crop = verifiedCrop(pid: agent.processIdentifier, owner: item.pid, icon: icon, display: display.frame)
        else { return nil }
        // MenuBarAgent can report the shared layer as offscreen even when the bar is visible.
        let layers = windows.filter {
            $0.windowLayer == 24 && $0.owningApplication?.processID == agent.processIdentifier &&
                $0.frame.intersects(display.frame)
        }
        guard !layers.isEmpty else { return nil }
        // Each Space has its own copy of the bar. Including several at once fails, and including
        // the menu bar itself paints its wallpaper-tinted background behind every icon.
        var captured: CGImage?
        // Start with the copy that already worked: retries for every icon would use up the budget.
        let rank = { (layer: SCWindow) in layer.windowID == self.workingLayer ? 0 : layer.isOnScreen ? 1 : 2 }
        for layer in layers.sorted(by: { rank($0) < rank($1) }) {
            guard !Task.isCancelled else { return nil }
            let filter = SCContentFilter(display: display, including: [layer])
            filter.includeMenuBar = false
            captured = await capture(filter, size: crop.size, crop: crop)
            if captured != nil {
                workingLayer = layer.windowID
                break
            }
        }
        guard let image = captured, !agent.isTerminated, !Task.isCancelled, authorized,
              crop == verifiedCrop(pid: agent.processIdentifier, owner: item.pid, icon: icon, display: display.frame)
        else { return nil }
        return Sample(item: item, image: image, window: nil)
    }

    private func capture(_ filter: SCContentFilter, size: CGSize, crop: CGRect?) async -> CGImage? {
        guard !Task.isCancelled, authorized else { return nil }
        let config = SCStreamConfiguration()
        let scale = min(3, max(1, CGFloat(filter.pointPixelScale)))
        config.width = Int((size.width * scale).rounded())
        config.height = Int((size.height * scale).rounded())
        config.showsCursor = false
        if let crop {
            config.sourceRect = crop
        } else {
            config.ignoreShadowsSingleWindow = true
            config.ignoreGlobalClipSingleWindow = true
        }
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config),
              image.width == config.width, image.height == config.height, Self.hasDetail(image), crop == nil || !Self.hasBackground(image) else { return nil }
        return image
    }

    private static func sampleRGBA(_ image: CGImage) -> [UInt8] {
        let side = 20
        guard let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return [] }
        return withExtendedLifetime(context) {
            Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: side * side * 4))
        }
    }

    static func hasColor(_ image: CGImage) -> Bool {
        let pixels = sampleRGBA(image)
        var colored = 0
        for offset in stride(from: 0, to: pixels.count, by: 4) {
            guard pixels[offset + 3] >= 64 else { continue }
            let red = pixels[offset], green = pixels[offset + 1], blue = pixels[offset + 2]
            // Premultiplied channels naturally discount faint antialiased edges.
            guard max(red, green, blue) - min(red, green, blue) >= 32 else { continue }
            colored += 1
            if colored >= 4 { return true }
        }
        return false
    }

    /// Whether an icon reads by its own colors. White or black glyphs vanish on a matching panel,
    /// even with a small colored badge.
    static func isMostlyColored(_ image: CGImage) -> Bool {
        let pixels = sampleRGBA(image)
        var opaque = 0
        var colored = 0
        for offset in stride(from: 0, to: pixels.count, by: 4) where pixels[offset + 3] >= 64 {
            opaque += 1
            let channels = pixels[offset..<(offset + 3)]
            // Undo premultiplication so antialiased edges count by their real color.
            if let low = channels.min(), let high = channels.max(),
               Int(high - low) * 255 >= 32 * Int(pixels[offset + 3]) { colored += 1 }
        }
        // A badge can outweigh the thin outline it sits on, so half isn't enough.
        return colored > 0 && colored * 4 >= opaque * 3
    }

    /// Menu bar icons have transparent corners; opaque ones mean the bar behind was captured too.
    static func hasBackground(_ image: CGImage) -> Bool {
        let pixels = sampleRGBA(image)
        guard pixels.count == 1600 else { return false }
        return [0, 19, 380, 399].allSatisfy { pixels[$0 * 4 + 3] >= 200 }
    }

    static func hasDetail(_ image: CGImage) -> Bool {
        let pixels = sampleRGBA(image)
        guard !pixels.isEmpty else { return false }
        // Include alpha so monochrome glyphs on a transparent background are retained.
        for channel in 0..<4 {
            var low = UInt8.max
            var high = UInt8.min
            for offset in stride(from: channel, to: pixels.count, by: 4) {
                low = min(low, pixels[offset])
                high = max(high, pixels[offset])
            }
            if high - low > 20 { return true }
        }
        return false
    }

    private static func validSize(_ rect: CGRect) -> Bool {
        rect.origin.x.isFinite && rect.origin.y.isFinite &&
        (8...96).contains(rect.size.width) && (8...48).contains(rect.size.height)
    }

    /// Intersect the app-provided frame with the independently verified group.
    /// Round inward so a fractional boundary cannot expose a neighboring item.
    static func crop(icon: CGRect, group: CGRect, bar: CGRect) -> CGRect? {
        guard validSize(icon), validSize(group), bar.contains(group), bar.contains(icon),
              abs(group.midX - icon.midX) <= 2, abs(group.midY - icon.midY) <= 2 else { return nil }
        let area = group.intersection(icon)
        let result = CGRect(
            x: ceil(area.minX) - bar.minX, y: ceil(area.minY) - bar.minY,
            width: floor(area.maxX) - ceil(area.minX), height: floor(area.maxY) - ceil(area.minY)
        )
        return validSize(result) ? result : nil
    }

    private func verifiedCrop(pid: pid_t, owner: pid_t, icon: CGRect, display: CGRect) -> CGRect? {
        let app = AXUIElementCreateApplication(pid)
        guard let windows: [AXUIElement] = read(app, kAXWindowsAttribute) else { return nil }
        for window in windows {
            guard !Task.isCancelled else { return nil }
            guard let bar = frame(window), bar.contains(icon), bar.height <= 48,
                  abs(bar.minY - display.minY) <= 1, display.contains(bar),
                  let groups: [AXUIElement] = read(window, kAXChildrenAttribute) else { continue }
            for group in groups {
                guard !Task.isCancelled else { return nil }
                guard let rect = frame(group),
                      let crop = Self.crop(icon: icon, group: rect, bar: bar),
                      let children: [AXUIElement] = read(group, kAXChildrenAttribute) else { continue }
                let owners = Set(([group] + children).compactMap { node -> pid_t? in
                    var id: pid_t = 0
                    guard AXUIElementGetPid(node, &id) == .success, id != pid else { return nil }
                    return id
                })
                guard owners == [owner] else { return nil }
                return crop.offsetBy(dx: bar.minX - display.minX, dy: bar.minY - display.minY)
            }
        }
        return nil
    }

    private func frame(_ element: AXUIElement) -> CGRect? {
        guard let origin: AXValue = read(element, kAXPositionAttribute),
              let size: AXValue = read(element, kAXSizeAttribute),
              AXValueGetType(origin) == .cgPoint, AXValueGetType(size) == .cgSize else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(origin, .cgPoint, &point), AXValueGetValue(size, .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    private func read<Value>(_ element: AXUIElement, _ attribute: String) -> Value? {
        var value: CFTypeRef?
        guard !Task.isCancelled, AXUIElementSetMessagingTimeout(element, 0.05) == .success,
              AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? Value
    }
}
