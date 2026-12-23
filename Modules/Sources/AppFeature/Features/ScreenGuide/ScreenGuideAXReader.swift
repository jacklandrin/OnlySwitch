import ApplicationServices
import ScreenGuide

/// Reads labelled controls of one window, breadth first, within fixed limits. Never performs an action.
actor ScreenGuideAXReader {
    static let shared = ScreenGuideAXReader()
    private static let maxElements = 1500
    private static let maxChildren = 200
    private static let budget: Duration = .milliseconds(1500)
    private static let attributes = [
        kAXRoleAttribute, kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute,
        kAXPositionAttribute, kAXSizeAttribute, kAXChildrenAttribute,
    ]

    func elements(pid: pid_t, windowFrame: CGRect?) -> [ScreenGuideElement] {
        guard AXIsProcessTrusted(), pid > 0 else { return [] }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        guard let root = window(of: app, matching: windowFrame) else { return [] }
        let deadline = ContinuousClock.now + Self.budget
        var queue = [root]
        var next = 0
        var result: [ScreenGuideElement] = []
        while next < queue.count, next < Self.maxElements, ContinuousClock.now < deadline, !Task.isCancelled {
            let values = read(queue[next])
            next += 1
            queue += (values[6] as? [AXUIElement] ?? []).prefix(Self.maxChildren)
            guard let role = values[0] as? String, let frame = Self.frame(position: values[4], size: values[5]) else { continue }
            // Field contents are private and are not labels; only static text exposes its label as a value.
            let value = role == kAXStaticTextRole ? values[3] as? String : nil
            let labels = [values[1] as? String, values[2] as? String, value].compactMap { $0 }.filter { !$0.isEmpty }
            if !labels.isEmpty { result.append(ScreenGuideElement(labels: labels, role: role, frame: frame)) }
        }
        return result
    }

    private func window(of app: AXUIElement, matching frame: CGRect?) -> AXUIElement? {
        var raw: CFTypeRef?
        AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &raw)
        let windows = raw as? [AXUIElement] ?? []
        guard let frame else { return windows.first }
        return windows.first { window in
            let values = read(window)
            guard let other = Self.frame(position: values[4], size: values[5]) else { return false }
            return abs(other.minX - frame.minX) <= 4 && abs(other.minY - frame.minY) <= 4
                && abs(other.width - frame.width) <= 4 && abs(other.height - frame.height) <= 4
        }
    }

    /// Always as many values as `attributes`; missing ones are placeholders that fail every cast.
    private func read(_ element: AXUIElement) -> [AnyObject] {
        var raw: CFArray?
        AXUIElementCopyMultipleAttributeValues(element, Self.attributes as CFArray, AXCopyMultipleAttributeOptions(), &raw)
        let values = raw as? [AnyObject] ?? []
        return values.count == Self.attributes.count ? values : Array(repeating: kCFNull, count: Self.attributes.count)
    }

    private static func frame(position: AnyObject, size: AnyObject) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return CGRect(origin: origin, size: extent)
    }
}
