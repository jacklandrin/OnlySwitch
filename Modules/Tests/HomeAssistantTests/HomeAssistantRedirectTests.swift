import ComposableArchitecture
import Foundation
import Testing
@testable import HomeAssistant

/// The live transport. Tasks are created but never started, so nothing is sent.
struct HomeAssistantRedirectTests {
    private let url = URL(string: "wss://ha.example/api/websocket")!

    /// Also covers a redirect to the same host, which could still change the scheme or the port.
    @Test(arguments: ["https://evil.example/api/websocket", "http://ha.example/api/websocket", "https://ha.example/login"])
    func refusesRedirects(target: String) throws {
        let session = HomeAssistantWebSocketTransport.makeSession()
        defer { session.invalidateAndCancel() }
        let task = HomeAssistantWebSocketTransport.makeTask(for: url, in: session)
        let delegate = try #require(session.delegate as? any URLSessionTaskDelegate)
        let response = try #require(HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": target]))
        let request = URLRequest(url: try #require(URL(string: target)))

        let answers = LockIsolated<[URLRequest?]>([])
        let method: Void? = delegate.urlSession?(
            session, task: task, willPerformHTTPRedirection: response, newRequest: request,
            completionHandler: { answer in answers.withValue { $0.append(answer) } }
        )
        #expect(method != nil, "Without this method the system follows redirects")
        #expect(answers.value == [nil])
    }

    @Test func taskAcceptsLargeHomes() {
        let session = HomeAssistantWebSocketTransport.makeSession()
        defer { session.invalidateAndCancel() }
        let task = HomeAssistantWebSocketTransport.makeTask(for: url, in: session)
        #expect(task.maximumMessageSize == 16_777_216)
    }

    @Test(arguments: [
        (URLError(.serverCertificateUntrusted) as any Error & Sendable, HomeAssistantFailure.certificate),
        (URLError(.serverCertificateHasBadDate), .certificate),
        (URLError(.serverCertificateHasUnknownRoot), .certificate),
        (URLError(.serverCertificateNotYetValid), .certificate),
        // Any answer that is not an upgrade, including a refused redirect.
        (URLError(.badServerResponse), .notHomeAssistant),
        (URLError(.dataLengthExceedsMaximum), .messageTooLarge),
        (POSIXError(.EMSGSIZE), .messageTooLarge),
        (URLError(.cannotConnectToHost), .unreachable),
        (URLError(.timedOut), .unreachable),
        (URLError(.notConnectedToInternet), .unreachable),
        (POSIXError(.ECONNRESET), .unreachable),
        (HomeAssistantFailure.certificate, .certificate),
    ])
    func classifiesErrors(error: any Error & Sendable, failure: HomeAssistantFailure) {
        #expect(HomeAssistantFailure.classify(error) == failure)
    }
}
