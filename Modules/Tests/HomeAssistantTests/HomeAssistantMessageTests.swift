import Foundation
import Testing
@testable import HomeAssistant

struct HomeAssistantMessageTests {
    private func parse(_ frame: String) throws -> [HomeAssistantMessage] {
        try HomeAssistantMessage.parse(Data(frame.utf8))
    }

    @Test(arguments: [
        (Fixtures.authRequired, HomeAssistantMessage.authRequired),
        (Fixtures.authOK, .authOK),
        (Fixtures.authInvalid, .authInvalid),
        (Fixtures.pong(id: 7), .pong(id: 7)),
        (Fixtures.failure(id: 3, code: "not_found"), .failure(id: 3, code: "not_found")),
    ])
    func parsesSingleMessages(frame: String, message: HomeAssistantMessage) throws {
        #expect(try parse(frame) == [message])
    }

    @Test(arguments: ["null", #"{"context":{"id":"01H"}}"#, #"[{"id":"a"}]"#])
    func resultKeepsItsPayload(payload: String) throws {
        let message = try #require(try parse(Fixtures.result(id: 4, payload)).first)
        guard case let .result(id, data) = message else {
            Issue.record("Expected a result, got \(message)")
            return
        }
        #expect(id == 4)
        #expect(try json(String(decoding: data, as: UTF8.self)) == json(payload))
    }

    /// An error without details is still the answer to its command.
    @Test func failureWithoutDetailsKeepsItsID() throws {
        let message = try parse(#"{"id":5,"type":"result","success":false}"#).first
        guard case .failure(id: 5, code: _) = message else {
            Issue.record("Expected a failure, got \(String(describing: message))")
            return
        }
    }

    @Test func listFrameKeepsOrder() throws {
        #expect(try parse("[\(Fixtures.pong(id: 2)),\(Fixtures.failure(id: 1, code: "x")),\(Fixtures.pong(id: 3))]")
            == [.pong(id: 2), .failure(id: 1, code: "x"), .pong(id: 3)])
        #expect(try parse("[]") == [])
    }

    @Test func leavesOutUnknownMessagesOnly() throws {
        let frame = #"[{"type":"new_in_2030","id":1},{"id":2},{"type":5},\#(Fixtures.pong(id: 3))]"#
        #expect(try parse(frame) == [.pong(id: 3)])
    }

    @Test(arguments: ["", "{", "<html></html>", #"{"type":"pong","id":1"#, #""text""#, "42"])
    func brokenFrameIsAnError(frame: String) {
        #expect(throws: HomeAssistantMessageError.self) { try parse(frame) }
    }

    @Test(arguments: [
        (HomeAssistantRequest.supportedFeatures, #"{"id":9,"type":"supported_features","features":{"coalesce_messages":1}}"#),
        (.entityRegistry, #"{"id":9,"type":"config/entity_registry/list_for_display"}"#),
        (.deviceRegistry, #"{"id":9,"type":"config/device_registry/list"}"#),
        (.areaRegistry, #"{"id":9,"type":"config/area_registry/list"}"#),
        (.subscribeEntities, #"{"id":9,"type":"subscribe_entities"}"#),
        (.ping, #"{"id":9,"type":"ping"}"#),
    ])
    func encodesRequests(request: HomeAssistantRequest, expected: String) throws {
        #expect(try json(request.json(id: 9)) == json(expected))
    }

    @Test func tokenIsEscapedInAuth() throws {
        let expected: NSDictionary = ["type": "auth", "access_token": #"a"b\c"#]
        #expect(try json(HomeAssistantRequest.auth(token: #"a"b\c"#)) == expected)
    }
}
