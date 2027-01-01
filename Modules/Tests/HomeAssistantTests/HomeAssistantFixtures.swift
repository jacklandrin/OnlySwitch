import Foundation
import Testing
@testable import HomeAssistant

/// Server messages written from the documentation. Names and ids are invented.
enum Fixtures {
    static let authRequired = #"{"type":"auth_required","ha_version":"2026.12.4"}"#
    static let authOK = #"{"type":"auth_ok","ha_version":"2026.12.4"}"#
    static let authInvalid = #"{"type":"auth_invalid","message":"Invalid access token or password"}"#

    /// `result` of `config/entity_registry/list_for_display`.
    static let entityRegistry = #"""
    {"entity_categories":{"0":"config","1":"diagnostic"},"entities":[
      {"ei":"light.desk_lamp","di":"dev-lamp","ai":"office","lb":[],"pl":"hue","en":"Registry Lamp","ic":"mdi:lamp"},
      {"ei":"sensor.lamp_signal","di":"dev-lamp","ec":1,"pl":"hue"},
      {"ei":"number.lamp_fade","di":"dev-lamp","ec":0,"pl":"hue"},
      {"ei":"switch.pump","hb":true,"pl":"shelly"},
      {"ei":"scene.movie"}
    ]}
    """#

    /// `result` of `config/device_registry/list`.
    static let deviceRegistry = #"""
    [{"id":"dev-lamp","name":"Hue Lamp","name_by_user":"Lamp by the Window","area_id":"living_room"},
     {"id":"dev-pump","name":"Pump","name_by_user":null,"area_id":null}]
    """#

    /// `result` of `config/area_registry/list`.
    static let areaRegistry = #"[{"area_id":"living_room","name":"Living Room"},{"area_id":"office","name":"Office"}]"#

    /// `a` of the first event: a lit lamp at about 50 % and a switch that is off.
    static let initialStates = #"""
    {"light.desk_lamp":{"s":"on","a":{"friendly_name":"Desk Lamp","brightness":128,"supported_color_modes":["brightness"]},"c":"01H","lc":1767225600.5},
     "switch.pump":{"s":"off","a":{"friendly_name":"Pump"},"c":"01H","lc":1767225600.5}}
    """#

    static func result(id: Int, _ payload: String = "null") -> String {
        #"{"id":\#(id),"type":"result","success":true,"result":\#(payload)}"#
    }

    static func failure(id: Int, code: String = "unknown_error") -> String {
        #"{"id":\#(id),"type":"result","success":false,"error":{"code":"\#(code)","message":"Something failed"}}"#
    }

    static func pong(id: Int) -> String { #"{"id":\#(id),"type":"pong"}"# }

    /// `event` is the compressed event, such as `{"r":["light.desk_lamp"]}`.
    static func event(id: Int, _ event: String) -> String {
        #"{"id":\#(id),"type":"event","event":\#(event)}"#
    }

    static func added(_ states: String) -> String { #"{"a":\#(states)}"# }

    static func brightnessChange(_ value: Int, entity: String = "light.desk_lamp") -> String {
        #"{"c":{"\#(entity)":{"+":{"a":{"brightness":\#(value)},"lc":1767225700.5}}}}"#
    }
}

/// Parses JSON text into values that compare independent of key order and white space.
func json(_ text: String) throws -> NSObject {
    try #require(try JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed) as? NSObject)
}

func entityID(_ text: String) throws -> HomeAssistantEntityID {
    try #require(HomeAssistantEntityID(text))
}

func makeEntity(
    _ id: String,
    name: String = "Name",
    state: HomeAssistantStateValue = .off,
    colorModes: [String] = [],
    area: String? = nil,
    device: String? = nil,
    hidden: Bool = false
) throws -> HomeAssistantEntity {
    HomeAssistantEntity(
        id: try entityID(id),
        name: name,
        state: state,
        attributes: HomeAssistantAttributes(supportedColorModes: colorModes),
        areaID: area,
        deviceID: device,
        isHiddenByDefault: hidden
    )
}
