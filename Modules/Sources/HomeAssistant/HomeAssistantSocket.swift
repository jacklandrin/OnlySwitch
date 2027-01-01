import Foundation

/// One WebSocket. After an error or `close()`, every call throws. Errors are `HomeAssistantFailure`.
protocol HomeAssistantSocket: Sendable {
    func send(_ text: String) async throws
    /// The next complete message. Throws `CancellationError` if the task is cancelled.
    func receive() async throws -> Data
    func close() async
}

extension HomeAssistantFailure {
    /// Turns an error of `URLSessionWebSocketTask` into a reason. Unknown errors are `.unreachable`.
    static func classify(_ error: any Error) -> Self {
        if let failure = error as? HomeAssistantFailure { return failure }
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain, error.code == Int(EMSGSIZE) { return .messageTooLarge }
        guard error.domain == NSURLErrorDomain else { return .unreachable }
        switch URLError.Code(rawValue: error.code) {
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return .certificate
        case .badServerResponse:
            return .notHomeAssistant
        case .dataLengthExceedsMaximum:
            return .messageTooLarge
        default:
            return .unreachable
        }
    }
}

/// Builds the live session and tasks. The socket type around them conforms to `HomeAssistantSocket`.
enum HomeAssistantWebSocketTransport {
    static let maximumMessageSize = 16 * 1024 * 1024

    /// An ephemeral session whose delegate refuses every redirect.
    static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration, delegate: HomeAssistantRedirectBlocker(), delegateQueue: nil)
    }

    /// A task that is not started yet and accepts messages of up to 16 MiB.
    static func makeTask(for url: URL, in session: URLSession) -> URLSessionWebSocketTask {
        let task = session.webSocketTask(with: url)
        task.maximumMessageSize = maximumMessageSize
        return task
    }
}

/// The live socket. It has a session of its own, which `close()` invalidates.
///
/// The continuations of `send` and `receive` belong to Foundation, which ends them when the task is
/// cancelled.
final class HomeAssistantURLSessionSocket: HomeAssistantSocket {
    private let session: URLSession
    private let task: URLSessionWebSocketTask

    init(url: URL) {
        session = HomeAssistantWebSocketTransport.makeSession()
        task = HomeAssistantWebSocketTransport.makeTask(for: url, in: session)
        task.resume()
    }

    deinit {
        // A session keeps its delegate until it is invalidated.
        session.invalidateAndCancel()
    }

    func send(_ text: String) async throws {
        try await run { try await task.send(.string(text)) }
    }

    func receive() async throws -> Data {
        let message = try await run { try await task.receive() }
        switch message {
        case let .data(data): return data
        case let .string(text): return Data(text.utf8)
        @unknown default: throw HomeAssistantFailure.protocolError
        }
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }

    /// Cancelling the Swift task closes the socket.
    private func run<Value: Sendable>(
        isolation: isolated (any Actor)? = #isolation,
        _ operation: () async throws -> Value
    ) async throws -> Value {
        do {
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try await operation()
            } onCancel: { [task] in
                task.cancel(with: .goingAway, reason: nil)
            }
        } catch {
            try Task.checkCancellation()
            throw HomeAssistantFailure.classify(error)
        }
    }
}

/// Keeps the token on the origin the user entered.
final class HomeAssistantRedirectBlocker: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
