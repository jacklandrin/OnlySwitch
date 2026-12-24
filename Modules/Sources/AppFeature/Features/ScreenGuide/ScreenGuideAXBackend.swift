import ApplicationServices

enum ScreenGuideAXValue<Node> {
    case text(String), flag(Bool), number(Double), point(CGPoint), size(CGSize), range(Range<Int>), url(URL), node(Node), nodes([Node])
}

enum ScreenGuideAXRead<Node> {
    /// Missing attributes are left out.
    case values([String: ScreenGuideAXValue<Node>])
    case gone
    /// The app answered that it cannot say.
    case refused
    /// The app did not answer in time.
    case unanswered
}

/// Every Accessibility call that only reads, so tests can replace the other app. All a lesson ever gets.
protocol ScreenGuideAXReading: Sendable {
    associatedtype Node: Hashable

    func application(_ pid: pid_t) -> Node
    func read(_ attributes: [String], of node: Node) -> ScreenGuideAXRead<Node>
    /// Nil when the app did not answer in time.
    func actions(of node: Node) -> Set<String>?
    func isSettable(_ attribute: String, of node: Node) -> Bool
    func pid(of node: Node) -> pid_t?
}

enum ScreenGuideAXHit<Node> {
    case found(Node)
    case nothing
    /// Says nothing about what is there.
    case unanswered
}

/// Also the calls that change something. Only the engine of a run gets these.
protocol ScreenGuideAXBackend: ScreenGuideAXReading {
    /// What the app has at a place in global top-left coordinates. Changes nothing, but only the pointer needs it.
    func element(at place: CGPoint, of application: Node) -> ScreenGuideAXHit<Node>
    func perform(_ action: String, on node: Node) -> AXError
    func set(_ attribute: String, to text: String, of node: Node) -> AXError
    func focus(_ node: Node) -> AXError
}

/// The system. Blocks for up to the timeout, so it is called only from an actor with its own queue.
struct ScreenGuideSystemAXReader: ScreenGuideAXReading {
    private static let readTimeout: Float = 0.25

    func application(_ pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid) }

    func read(_ attributes: [String], of node: AXUIElement) -> ScreenGuideAXRead<AXUIElement> {
        // A timeout covers only the object it is set on, so every queried element needs its own.
        AXUIElementSetMessagingTimeout(node, Self.readTimeout)
        var raw: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(node, attributes as CFArray, AXCopyMultipleAttributeOptions(), &raw)
        if error == .invalidUIElement { return .gone }
        if error == .cannotComplete { return .unanswered }
        guard error == .success, let values = raw as? [AnyObject], values.count == attributes.count else { return .refused }
        var result: [String: ScreenGuideAXValue<AXUIElement>] = [:]
        for (attribute, value) in zip(attributes, values) { result[attribute] = Self.value(value) }
        return .values(result)
    }

    func actions(of node: AXUIElement) -> Set<String>? {
        AXUIElementSetMessagingTimeout(node, Self.readTimeout)
        var names: CFArray?
        if AXUIElementCopyActionNames(node, &names) == .cannotComplete { return nil }
        return Set(names as? [String] ?? [])
    }

    func isSettable(_ attribute: String, of node: AXUIElement) -> Bool {
        AXUIElementSetMessagingTimeout(node, Self.readTimeout)
        var result: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(node, attribute as CFString, &result) == .success && result.boolValue
    }

    func pid(of node: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(node, &pid) == .success ? pid : nil
    }

    /// Nil for placeholders of attributes that could not be read.
    private static func value(_ raw: AnyObject) -> ScreenGuideAXValue<AXUIElement>? {
        switch CFGetTypeID(raw) {
        case CFStringGetTypeID(): return (raw as? String).map { .text($0) }
        case CFAttributedStringGetTypeID(): return (raw as? NSAttributedString).map { .text($0.string) }
        case CFBooleanGetTypeID(): return (raw as? Bool).map { .flag($0) }
        case CFNumberGetTypeID(): return (raw as? Double).map { .number($0) }
        case CFURLGetTypeID(): return (raw as? URL).map { .url($0) }
        case AXUIElementGetTypeID(): return .node(raw as! AXUIElement)
        case CFArrayGetTypeID(): return (raw as? [AXUIElement]).map { .nodes($0) }
        case AXValueGetTypeID():
            let value = raw as! AXValue
            var point = CGPoint.zero, size = CGSize.zero, range = CFRange()
            if AXValueGetValue(value, .cgPoint, &point) { return .point(point) }
            if AXValueGetValue(value, .cgSize, &size) { return .size(size) }
            guard AXValueGetValue(value, .cfRange, &range) else { return nil }
            return self.range(range).map { .range($0) }
        default: return nil
        }
    }

    /// Apps report "not found" as a huge location, so the end can overflow.
    static func range(_ range: CFRange) -> Range<Int>? {
        let (end, overflows) = range.location.addingReportingOverflow(range.length)
        guard range.location >= 0, range.length >= 0, !overflows else { return nil }
        return range.location..<end
    }
}

struct ScreenGuideSystemAX: ScreenGuideAXBackend {
    /// Some buttons answer only when their work is done.
    private static let actionTimeout: Float = 2
    private static let hitTimeout: Float = 0.25
    private let reader = ScreenGuideSystemAXReader()

    func application(_ pid: pid_t) -> AXUIElement { reader.application(pid) }
    func read(_ attributes: [String], of node: AXUIElement) -> ScreenGuideAXRead<AXUIElement> { reader.read(attributes, of: node) }
    func actions(of node: AXUIElement) -> Set<String>? { reader.actions(of: node) }
    func isSettable(_ attribute: String, of node: AXUIElement) -> Bool { reader.isSettable(attribute, of: node) }
    func pid(of node: AXUIElement) -> pid_t? { reader.pid(of: node) }

    func element(at place: CGPoint, of application: AXUIElement) -> ScreenGuideAXHit<AXUIElement> {
        AXUIElementSetMessagingTimeout(application, Self.hitTimeout)
        var element: AXUIElement?
        return switch AXUIElementCopyElementAtPosition(application, Float(place.x), Float(place.y), &element) {
        case .success: element.map { .found($0) } ?? .nothing
        case .noValue, .notImplemented: .nothing
        default: .unanswered
        }
    }

    func perform(_ action: String, on node: AXUIElement) -> AXError {
        AXUIElementSetMessagingTimeout(node, Self.actionTimeout)
        return AXUIElementPerformAction(node, action as CFString)
    }

    func set(_ attribute: String, to text: String, of node: AXUIElement) -> AXError {
        AXUIElementSetMessagingTimeout(node, Self.actionTimeout)
        return AXUIElementSetAttributeValue(node, attribute as CFString, text as CFString)
    }

    func focus(_ node: AXUIElement) -> AXError {
        AXUIElementSetMessagingTimeout(node, Self.actionTimeout)
        return AXUIElementSetAttributeValue(node, kAXFocusedAttribute as CFString, kCFBooleanTrue)
    }
}
