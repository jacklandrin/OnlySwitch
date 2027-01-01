import CryptoKit
import Foundation
import RemoteTransport
import Testing
@testable import RemoteCore

struct RemoteHomeAssistantContractTests {
    private static let id = UUID(uuidString: "6F1C1E4B-54A5-4C39-9F5E-0B6C5A1E2D3F")!
    private static let lamp = RemoteHomeAssistantEntity(
        id: "light.desk_lamp", name: "Desk Lamp", state: "on", section: "Office", device: "Lamp",
        symbol: "lightbulb.fill", control: .dimmableLight, brightness: 50, isSelected: true, canOperate: true
    )
    private static let sensor = RemoteHomeAssistantEntity(
        id: "sensor.signal", name: "Signal", state: "-61", unit: "dBm", deviceClass: "signal_strength",
        symbol: "sensor", control: .readOnly, isSelected: false, canOperate: false
    )

    private static func command(_ action: RemoteHomeAssistantCommand.Action) -> RemoteMessage {
        .homeAssistantCommand(.init(requestID: id, entityID: "light.desk_lamp", action: action))
    }

    private func decode<Value: Decodable>(_ json: String, as type: Value.Type = Value.self) throws -> Value {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func sent(_ entity: RemoteHomeAssistantEntity) throws -> RemoteHomeAssistantEntity {
        try JSONDecoder().decode(RemoteHomeAssistantEntity.self, from: JSONEncoder().encode(entity))
    }

    // MARK: - Messages

    @Test(arguments: [
        RemoteMessage.homeAssistantSubscriptionUpdate(.init(id: id, scope: .none)),
        .homeAssistantSubscriptionUpdate(.init(id: id, scope: .all)),
        .homeAssistantSubscriptionUpdate(.init(id: id, scope: .entities(["light.a", "scene.b"]))),
        .homeAssistantSubscriptionUpdate(.init(id: id, scope: .all(and: ["light.a"]))),
        .homeAssistantSnapshot(.init(subscriptionID: id, status: .connected, entities: [lamp, sensor])),
        .homeAssistantSnapshot(.init(subscriptionID: id, status: .notConfigured, entities: [])),
        command(.turnOn), command(.turnOff), command(.run), command(.press), command(.unsupported),
        command(.setBrightness(percent: 40, isFinal: false)), command(.setBrightness(percent: 0, isFinal: true)),
        .homeAssistantCommandResult(.init(requestID: id, failure: nil)),
        .homeAssistantCommandResult(.init(requestID: id, failure: .unconfirmed)),
    ])
    func messagesRoundTrip(message: RemoteMessage) throws {
        #expect(try JSONDecoder().decode(RemoteMessage.self, from: JSONEncoder().encode(message)) == message)
    }

    @Test func versionGate() throws {
        let old = RemoteProtocolVersion(major: 1, minor: 15)
        #expect(RemoteProtocolVersion.current == .init(major: 1, minor: 16))
        #expect(RemoteProtocolVersion.current.supportsHomeAssistantRemote)
        #expect(old.supportsHomeAssistantRemote == false)
        // Whichever side is older decides.
        #expect(try #require(RemoteProtocolVersion.current.negotiated(with: old)).supportsHomeAssistantRemote == false)
        #expect(try #require(old.negotiated(with: .current)).supportsHomeAssistantRemote == false)
    }

    // MARK: - Newer peers. An error while decoding would close the session.

    @Test func anUnknownStatusMeansOffline() throws {
        let snapshot: RemoteHomeAssistantSnapshot = try decode(
            #"{"subscriptionID":"\#(Self.id)","status":"somethingNew","entities":[]}"#
        )
        #expect(snapshot.status == .offline)
    }

    @Test func anUnknownControlIsReadOnlyAndMissingDetailsAreQuiet() throws {
        let entity: RemoteHomeAssistantEntity = try decode(
            #"{"id":"cover.door","name":"Door","state":"open","control":"cover","somethingNew":1}"#
        )
        #expect(entity.control == .readOnly)
        #expect(entity.canOperate == false)
        #expect(entity.isSelected == false)
        #expect(entity.brightness == nil)
        #expect(entity.section == nil)
        #expect(entity.symbol.isEmpty == false)
    }

    @Test func anUnknownFailureIsUnconfirmedAndNeverASuccess() throws {
        let result: RemoteHomeAssistantCommandResult = try decode(
            #"{"requestID":"\#(Self.id)","failure":"somethingNew"}"#
        )
        #expect(result.failure == .unconfirmed)
        let success: RemoteHomeAssistantCommandResult = try decode(#"{"requestID":"\#(Self.id)"}"#)
        #expect(success.failure == nil)
    }

    /// It keeps its request id, so the Mac can answer it.
    @Test(arguments: [#"{"kind":"openCover"}"#, #"{"kind":"setBrightness"}"#, #"{"kind":5}"#, "{}", #""turnOn""#])
    func anUnknownActionIsUnsupported(action: String) throws {
        let command: RemoteHomeAssistantCommand = try decode(
            #"{"requestID":"\#(Self.id)","entityID":"cover.door","action":\#(action)}"#
        )
        #expect(command == .init(requestID: Self.id, entityID: "cover.door", action: .unsupported))
    }

    @Test(arguments: [
        (#"{"kind":"turnOn"}"#, .turnOn), (#"{"kind":"press","percent":3}"#, .press),
        (#"{"kind":"setBrightness","percent":40,"isFinal":false}"#, .setBrightness(percent: 40, isFinal: false)),
        (#"{"kind":"setBrightness","percent":40}"#, .setBrightness(percent: 40, isFinal: true)),
        (#"{"kind":"setBrightness","percent":-7}"#, .setBrightness(percent: 0, isFinal: true)),
        (#"{"kind":"setBrightness","percent":900}"#, .setBrightness(percent: 100, isFinal: true)),
    ] as [(String, RemoteHomeAssistantCommand.Action)])
    func actionsOnTheWire(json: String, action: RemoteHomeAssistantCommand.Action) throws {
        #expect(try decode(json, as: RemoteHomeAssistantCommand.Action.self) == action)
    }

    /// Only the closed list of actions can be expressed.
    @Test func aCommandCarriesNoServiceOrData() throws {
        let data = try JSONEncoder().encode(RemoteHomeAssistantCommand(
            requestID: Self.id, entityID: "light.a", action: .setBrightness(percent: 1, isFinal: true)
        ))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["requestID", "entityID", "action"])
        #expect(Set(try #require(object["action"] as? [String: Any]).keys) == ["kind", "percent", "isFinal"])
    }

    // MARK: - Limits, for what is created here and for what arrives

    @Test func aScopeIsLimitedAndHasEachIDOnce() throws {
        let many = (0..<400).map { "light.l\($0)" }
        #expect(RemoteHomeAssistantScope.entities(many).entityIDs == Array(many.prefix(256)))
        let doubled = ["light.b", "light.a", "light.b", String(repeating: "x", count: 256)]
        #expect(RemoteHomeAssistantScope.entities(doubled).entityIDs == ["light.b", "light.a"])

        let list = try #require(String(data: JSONEncoder().encode(many + many), encoding: .utf8))
        let arrived: RemoteHomeAssistantScope = try decode(#"{"includesSelected":true,"entityIDs":\#(list)}"#)
        #expect(arrived == .all(and: Array(many.prefix(256))))
    }

    @Test func missingPartsOfAScopeAskForNothing() throws {
        let scope: RemoteHomeAssistantScope = try decode("{}")
        #expect(scope == .none)
        #expect(scope.isEmpty)
        #expect(RemoteHomeAssistantScope.all.isEmpty == false)
        #expect(RemoteHomeAssistantScope.entities(["light.a"]).isEmpty == false)
    }

    @Test func aSnapshotIsLimited() throws {
        let entities = (0..<600).map { Self.entity("light.l\($0)", text: "a") }
        #expect(Self.snapshot(entities).entities.map(\.id) == entities.prefix(500).map(\.id))
        let list = try #require(String(data: JSONEncoder().encode(entities), encoding: .utf8))
        let arrived: RemoteHomeAssistantSnapshot = try decode(
            #"{"subscriptionID":"\#(Self.id)","status":"connected","entities":\#(list)}"#
        )
        #expect(arrived.entities.count == 500)
    }

    /// 1,000 characters each: one byte, three bytes, and one character of many bytes.
    @Test(arguments: ["x", "漢", "👨‍👩‍👧‍👦"])
    func textsAreLimitedInCharactersAndBytes(character: String) throws {
        let long = String(repeating: character, count: 1_000)
        for entity in [Self.entity("light.a", text: long), try sent(Self.entity("light.a", text: long))] {
            let texts = [
                (entity.name, 120, 512), (entity.state, 64, 256), (entity.section ?? "", 80, 256),
                (entity.device ?? "", 80, 256), (entity.unit ?? "", 16, 64), (entity.deviceClass ?? "", 64, 64),
                (entity.symbol, 64, 64),
            ]
            for (text, characters, bytes) in texts {
                #expect(text.count <= characters)
                #expect(text.utf8.count <= bytes)
                #expect(text == String(repeating: character, count: text.count), "Never cut inside a character")
                // The next character would be too much.
                #expect(text.count == characters || text.utf8.count + character.utf8.count > bytes)
            }
        }
    }

    @Test func controlCharactersAreRemoved() throws {
        let entity = Self.entity("light.a", text: "a\u{0}\u{1B}\nb")
        #expect(entity.name == "ab")
        #expect(entity.state == "ab")
        #expect(entity.section == "ab")
    }

    @Test(arguments: [(-4, 0), (0, 0), (55, 55), (100, 100), (260, 100)])
    func brightnessIsAPercentage(value: Int, shown: Int) throws {
        #expect(Self.entity("light.a", text: "a", brightness: value).brightness == shown)
        let json = #"{"id":"light.a","name":"A","state":"on","control":"dimmableLight","brightness":\#(value)}"#
        #expect(try decode(json, as: RemoteHomeAssistantEntity.self).brightness == shown)
    }

    /// Quotation marks and slashes take two bytes in JSON.
    @Test(arguments: ["\"", "/", "漢", "👨‍👩‍👧‍👦"])
    func theLargestSnapshotFitsOneEncryptedFrame(character: String) throws {
        let long = String(repeating: character, count: 1_000)
        let entities = (0..<600).map { index in
            Self.entity("light.\(index)_" + String(repeating: "x", count: 244), text: long, brightness: 100)
        }
        let message = RemoteMessage.homeAssistantSnapshot(Self.snapshot(entities))
        let key = SymmetricKey(size: .bits256)
        let crypto = RemoteSessionCrypto(sendKey: key, receiveKey: key, noncePrefix: 1)
        let frame = try RemoteFrameCodec().encode(.encrypted(crypto.seal(message)), sequence: 0)
        #expect(frame.count < RemoteFrameCodec.protocolMaximumPayloadSize)
    }

    private static func entity(_ id: String, text: String, brightness: Int? = nil) -> RemoteHomeAssistantEntity {
        .init(
            id: id, name: text, state: text, unit: text, deviceClass: text, section: text, device: text, symbol: text,
            control: .dimmableLight, brightness: brightness, isSelected: true, canOperate: true
        )
    }

    private static func snapshot(_ entities: [RemoteHomeAssistantEntity]) -> RemoteHomeAssistantSnapshot {
        .init(subscriptionID: id, status: .connected, entities: entities)
    }
}
