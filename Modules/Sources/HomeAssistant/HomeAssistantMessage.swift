import Foundation

/// The frame is not JSON, or neither an object nor a list of objects.
struct HomeAssistantMessageError: Error, Equatable {}

/// A message from the server.
enum HomeAssistantMessage: Equatable, Sendable {
    case authRequired
    case authOK
    case authInvalid
    /// `payload` is the JSON of `result`, which may be `null`.
    case result(id: Int, payload: Data)
    case failure(id: Int, code: String)
    case pong(id: Int)
    /// An event of `subscribe_entities`.
    case event(id: Int, HomeAssistantStateEvent)

    /// Accepts one object or a list of them at any time. Messages of an unknown type are left out.
    static func parse(_ frame: Data) throws(HomeAssistantMessageError) -> [HomeAssistantMessage] {
        let object = HomeAssistantJSON.object(frame)
        let list: [Any]
        if let single = object as? [String: Any] {
            list = [single]
        } else if let many = object as? [Any], many.allSatisfy({ $0 is [String: Any] }) {
            list = many
        } else {
            throw HomeAssistantMessageError()
        }
        return list.compactMap { ($0 as? [String: Any]).flatMap(message) }
    }

    private static func message(_ object: [String: Any]) -> HomeAssistantMessage? {
        let id = object["id"] as? Int
        switch object["type"] as? String {
        case "auth_required":
            return .authRequired
        case "auth_ok":
            return .authOK
        case "auth_invalid":
            return .authInvalid
        case "pong":
            return id.map { .pong(id: $0) }
        case "result":
            guard let id else { return nil }
            if object["success"] as? Bool == true {
                let payload = HomeAssistantJSON.data(object["result"] ?? NSNull()) ?? Data("null".utf8)
                return .result(id: id, payload: payload)
            }
            let code = (object["error"] as? [String: Any])?["code"] as? String
            return .failure(id: id, code: code?.homeAssistantSanitized ?? "unknown")
        case "event":
            guard let id, let event = object["event"] as? [String: Any] else { return nil }
            return .event(id: id, HomeAssistantStateEvent(event))
        default:
            return nil
        }
    }
}

/// A message to the server.
enum HomeAssistantRequest: Equatable, Sendable {
    case supportedFeatures
    case entityRegistry
    case deviceRegistry
    case areaRegistry
    case subscribeEntities
    case ping
    case call(HomeAssistantServiceCall)

    func json(id: Int) -> String {
        var object: [String: Any] = ["id": id]
        switch self {
        case .supportedFeatures:
            object["type"] = "supported_features"
            object["features"] = ["coalesce_messages": 1]
        case .entityRegistry:
            object["type"] = "config/entity_registry/list_for_display"
        case .deviceRegistry:
            object["type"] = "config/device_registry/list"
        case .areaRegistry:
            object["type"] = "config/area_registry/list"
        case .subscribeEntities:
            object["type"] = "subscribe_entities"
        case .ping:
            object["type"] = "ping"
        case let .call(call):
            object["type"] = "call_service"
            object["domain"] = call.domain
            object["service"] = call.service
            object["target"] = ["entity_id": call.entityID.rawValue]
            if let brightness = call.brightness {
                object["service_data"] = ["brightness": brightness]
            }
        }
        return HomeAssistantJSON.text(object)
    }

    /// The only message with the token, and the only one without an id.
    static func auth(token: String) -> String {
        HomeAssistantJSON.text(["type": "auth", "access_token": token])
    }
}
