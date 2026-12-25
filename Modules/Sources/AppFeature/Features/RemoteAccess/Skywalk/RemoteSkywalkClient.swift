import Foundation
import RemoteCore

/// The phone's voice on its way to Skywalk. Both calls only queue, because the session's message loop waits for them.
struct RemoteSkywalkClient: Sendable {
    /// Must not block; called on the main actor.
    typealias Report = @Sendable (RemoteSkywalkVoiceStatus) -> Void

    var handle: @Sendable (_ sessionID: UUID, _ message: RemoteSkywalkVoiceMessage, _ report: @escaping Report) -> Void
    var endSession: @Sendable (_ sessionID: UUID) -> Void

    static let unavailable = Self(
        handle: { _, message, report in
            if message.content == .begin { report(.init(utteranceID: message.utteranceID, state: .failed(.unsupported))) }
        },
        endSession: { _ in }
    )

    static var live: Self {
        guard #available(macOS 26.0, *) else { return .unavailable }
        return Self(
            handle: { RemoteSkywalkInbox.shared.send(.message(sessionID: $0, $1, $2)) },
            endSession: { RemoteSkywalkInbox.shared.send(.sessionEnded($0)) }
        )
    }
}

/// Keeps the order of what the sessions send until the main actor has time.
final class RemoteSkywalkInbox: Sendable {
    enum Item: Sendable {
        case message(sessionID: UUID, RemoteSkywalkVoiceMessage, RemoteSkywalkClient.Report)
        case sessionEnded(UUID)
    }

    static let shared = RemoteSkywalkInbox()
    /// For one reader, the coordinator.
    let items: AsyncStream<Item>
    private let continuation: AsyncStream<Item>.Continuation

    init() { (items, continuation) = AsyncStream.makeStream(of: Item.self) }
    func send(_ item: Item) { continuation.yield(item) }
}
