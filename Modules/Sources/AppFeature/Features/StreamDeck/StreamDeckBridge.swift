import Dispatch
import Extensions
import Foundation
import OSLog

@MainActor
final class StreamDeckBridge {
    private static let connectionLimit = 8
    private let directory: URL
    private let connectionTimeLimit: DispatchTimeInterval
    private let respond: @MainActor @Sendable (StreamDeckRequest) async -> StreamDeckResponse
    private var listener: StreamDeckLocalSocket?
    private var listenerSource: (any DispatchSourceRead)?
    private var clients: [UUID: StreamDeckConnection] = [:]
    private var requests: [UUID: Task<Void, Never>] = [:]

    init(
        directory: URL,
        connectionTimeLimit: DispatchTimeInterval = .seconds(5),
        respond: @escaping @MainActor @Sendable (StreamDeckRequest) async -> StreamDeckResponse
    ) {
        self.directory = directory
        self.connectionTimeLimit = connectionTimeLimit
        self.respond = respond
    }

    func start() {
        guard listener == nil else { return }
        do {
            let listener = try StreamDeckLocalSocket(directory: directory, backlog: Int32(Self.connectionLimit))
            let source = listener.descriptor.readSource()
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.acceptClient() }
            }
            self.listener = listener
            self.listenerSource = source
            source.activate()
        } catch {
            Logger.app.error("Could not start the Stream Deck bridge: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        listenerSource?.cancel()
        listenerSource = nil
        listener = nil
        for id in Array(clients.keys) {
            closeClient(id)
        }
    }

    private func acceptClient() {
        guard let descriptor = listener?.acceptClient(), clients.count < Self.connectionLimit else { return }

        let id = UUID()
        let client = StreamDeckConnection(
            descriptor: descriptor,
            timeLimit: connectionTimeLimit,
            request: { [weak self] data in self?.handleFrame(data, from: id) },
            close: { [weak self] in self?.closeClient(id) }
        )
        clients[id] = client
        client.start()
    }

    private func handleFrame(_ frame: Data?, from id: UUID) {
        guard let request = frame.flatMap(StreamDeckRequest.init(frame:)) else {
            send(.init(error: .invalidRequest), to: id)
            return
        }
        guard requests.count < Self.connectionLimit else {
            send(.init(error: .unavailable), to: id)
            return
        }

        requests[id] = Task { [weak self, respond] in
            guard !Task.isCancelled else {
                self?.requests[id] = nil
                return
            }
            let response = await respond(request)
            self?.requests[id] = nil
            if !Task.isCancelled {
                self?.send(response, to: id)
            }
        }
    }

    private func send(_ response: StreamDeckResponse, to id: UUID) {
        guard let client = clients[id], var frame = try? JSONEncoder().encode(response) else {
            closeClient(id)
            return
        }
        frame.append(0x0A)
        client.send(frame)
    }

    private func closeClient(_ id: UUID) {
        clients.removeValue(forKey: id)?.stop()
        requests[id]?.cancel()
    }
}
