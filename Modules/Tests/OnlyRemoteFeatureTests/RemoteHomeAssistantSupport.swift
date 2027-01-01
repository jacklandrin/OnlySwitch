import ComposableArchitecture
import Foundation
import RemoteCore
@testable import OnlyRemoteFeature

/// Records what would leave for the Mac, and can hold it back like a slow network.
actor HomeAssistantConnectionSpy {
    enum Message: Equatable {
        case subscription(RemoteHomeAssistantSubscription)
        case command(RemoteHomeAssistantCommand)
    }

    /// In the order in which the sends began.
    private(set) var messages: [Message] = []
    private var running = 0
    private(set) var mostAtOnce = 0
    private var isHeld = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var failure: RemoteProtocolError?

    var subscriptions: [RemoteHomeAssistantSubscription] {
        messages.compactMap { if case let .subscription(value) = $0 { value } else { nil } }
    }

    var scopes: [RemoteHomeAssistantScope] { subscriptions.map(\.scope) }

    var commands: [RemoteHomeAssistantCommand] {
        messages.compactMap { if case let .command(value) = $0 { value } else { nil } }
    }

    var actions: [RemoteHomeAssistantCommand.Action] { commands.map(\.action) }

    func fail(with error: RemoteProtocolError?) { failure = error }
    func hold() { isHeld = true }

    func release() {
        isHeld = false
        let waiting = waiting
        self.waiting = []
        for continuation in waiting { continuation.resume() }
    }

    /// Only the send that waits longest; later ones are still held.
    func releaseFirst() {
        if waiting.isEmpty == false { waiting.removeFirst().resume() }
    }

    func record(_ message: Message) async throws {
        messages.append(message)
        running += 1
        mostAtOnce = max(mostAtOnce, running)
        defer { running -= 1 }
        if isHeld { await withCheckedContinuation { waiting.append($0) } }
        if let failure { throw failure }
    }
}

extension RemoteConnectionClient {
    mutating func record(to spy: HomeAssistantConnectionSpy) {
        setHomeAssistantSubscription = { try await spy.record(.subscription($0)) }
        sendHomeAssistant = { try await spy.record(.command($0)) }
    }
}

extension RemoteHomeAssistantEntity {
    static func fixture(
        _ id: String = "light.desk_lamp", name: String? = nil, state: String = "off",
        control: Control = .dimmableLight, brightness: Int? = nil, section: String? = nil, device: String? = nil,
        unit: String? = nil, deviceClass: String? = nil, symbol: String = "lightbulb",
        isSelected: Bool = true, canOperate: Bool = true
    ) -> Self {
        .init(
            id: id, name: name ?? "Name of \(id)", state: state, unit: unit, deviceClass: deviceClass,
            section: section, device: device, symbol: symbol, control: control,
            brightness: control == .dimmableLight ? brightness ?? 0 : brightness,
            isSelected: isSelected, canOperate: canOperate
        )
    }

    static let lamp = fixture("light.desk_lamp", name: "Desk Lamp", state: "on", brightness: 40)
    static let plug = fixture("switch.coffee", name: "Coffee", state: "off", control: .toggle, symbol: "power")
    static let scene = fixture("scene.movie", name: "Movie", state: "unknown", control: .run, symbol: "theatermasks")
    static let button = fixture("button.restart", name: "Restart", state: "unknown", control: .press, symbol: "button.programmable")
    static let sensor = fixture(
        "sensor.temperature", name: "Temperature", state: "21.5", control: .readOnly, unit: "°C", symbol: "sensor",
        canOperate: false
    )
    static let home = [lamp, plug, scene, button, sensor]
}

extension RemoteHomeAssistantFeature.State {
    static let testMacID = UUID(uuidString: "00000000-0000-0000-0000-000000000701")!
    static let testSubscriptionID = UUID(uuidString: "00000000-0000-0000-0000-000000000711")!

    /// Subscribed, with an answer of the Mac.
    static func live(
        _ entities: [RemoteHomeAssistantEntity] = RemoteHomeAssistantEntity.home,
        status: RemoteHomeAssistantSnapshot.Status = .connected,
        scope: RemoteHomeAssistantScope = .all, isEntitled: Bool = true
    ) -> Self {
        var state = Self()
        state.selectedMacID = testMacID
        state.connectionState = .authenticated
        state.isEntitled = isEntitled
        state.scope = scope
        state.subscription = .init(id: testSubscriptionID, scope: scope)
        state.snapshot = .init(subscriptionID: testSubscriptionID, status: status, entities: entities)
        state.snapshotScope = scope
        return state
    }
}

extension TestStore {
    /// Lets effects run and applies what they send, without waiting for those that wait for the clock.
    func drain() async {
        for _ in 0..<12 {
            await Task.megaYield()
            await skipReceivedActions(strict: false)
        }
    }
}
