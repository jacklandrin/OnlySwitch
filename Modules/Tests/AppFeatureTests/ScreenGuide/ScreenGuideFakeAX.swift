import ApplicationServices
import ComposableArchitecture
import Foundation
@testable import AppFeature

/// An app made of dictionaries. No test touches a real one.
final class FakeAX: ScreenGuideAXBackend {
    typealias Node = Int
    typealias Value = ScreenGuideAXValue<Int>

    struct Element: Sendable {
        var attributes: [String: UncheckedSendable<Value>] = [:]
        var actions: Set<String> = []
        var settable: Set<String> = []
        var pid: pid_t = 42
    }

    let elements = LockIsolated<[Int: Element]>([:])
    let calls = LockIsolated<[String]>([])
    let secretReads = LockIsolated(0)
    let menuBarReads = LockIsolated(0)
    /// Nodes whose app does not answer in time.
    let silent = LockIsolated<Set<Int>>([])
    /// Runs in place of the other app when something is done to a node.
    let react = LockIsolated<@Sendable (FakeAX, String) -> AXError>({ _, _ in .success })

    /// The node at a place, or nil where there is nothing.
    let onPoint = LockIsolated<@Sendable (CGPoint) -> Int?>({ _ in nil })
    let onRead = LockIsolated<@Sendable (Int, [String]) -> Void>({ _, _ in })
    let isPointSilent = LockIsolated(false)

    func application(_ pid: pid_t) -> Int { 0 }
    func element(at place: CGPoint, of application: Int) -> ScreenGuideAXHit<Int> {
        if isPointSilent.value { return .unanswered }
        return onPoint.value(place).map { .found($0) } ?? .nothing
    }
    func read(_ attributes: [String], of node: Int) -> ScreenGuideAXRead<Int> {
        onRead.value(node, attributes)
        if attributes.contains(kAXMenuBarAttribute) { menuBarReads.withValue { $0 += 1 } }
        if silent.value.contains(node) { return .unanswered }
        guard let element = elements.value[node] else { return .gone }
        if attributes.contains(kAXValueAttribute), case .text(kAXSecureTextFieldSubrole) = element.attributes[kAXSubroleAttribute]?.value {
            secretReads.withValue { $0 += 1 }
        }
        return .values(element.attributes.filter { attributes.contains($0.key) }.mapValues(\.value))
    }
    func actions(of node: Int) -> Set<String>? { silent.value.contains(node) ? nil : elements.value[node]?.actions ?? [] }
    func isSettable(_ attribute: String, of node: Int) -> Bool { elements.value[node]?.settable.contains(attribute) ?? false }
    func pid(of node: Int) -> pid_t? { elements.value[node]?.pid }
    func perform(_ action: String, on node: Int) -> AXError { did("\(action) \(node)") }
    func set(_ attribute: String, to text: String, of node: Int) -> AXError { did("\(attribute)=\(text) \(node)") }
    func focus(_ node: Int) -> AXError { did("focus \(node)") }
    private func did(_ call: String) -> AXError {
        calls.withValue { $0.append(call) }
        return react.value(self, call)
    }

    func put(_ node: Int, _ attribute: String, _ value: Value) {
        let value = UncheckedSendable(value)
        elements.withValue { $0[node, default: Element()].attributes[attribute] = value }
    }
    func add(
        _ node: Int, _ role: String, _ title: String = "", in parent: Int, frame: CGRect = CGRect(x: 20, y: 20, width: 80, height: 20),
        actions: Set<String> = [], settable: Set<String> = [], pid: pid_t = 42
    ) {
        elements.withValue { $0[node] = Element(actions: actions, settable: settable, pid: pid) }
        put(node, kAXRoleAttribute, .text(role))
        put(node, kAXTitleAttribute, .text(title))
        put(node, kAXPositionAttribute, .point(frame.origin))
        put(node, kAXSizeAttribute, .size(frame.size))
        let siblings: [Int] = if case let .nodes(nodes) = elements.value[parent]?.attributes[kAXChildrenAttribute]?.value { nodes } else { [] }
        put(parent, kAXChildrenAttribute, .nodes(siblings + [node]))
        put(node, kAXParentAttribute, .node(parent))
    }
}
