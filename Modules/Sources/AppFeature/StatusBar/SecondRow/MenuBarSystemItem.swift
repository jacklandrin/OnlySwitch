import CoreAudio
import Foundation

/// Menu extras such as Sound and Wi-Fi, which MenuBarAgent draws on behalf of the system.
enum MenuBarSystemItem {
    static let agentBundle = "com.apple.MenuBarAgent"
    private static let identifierPrefix = "com.apple.menuextra."
    private static let keyPrefix = "id:" + identifierPrefix

    static func key(identifier: String?) -> String? {
        guard let identifier, identifier.hasPrefix(identifierPrefix) else { return nil }
        // The clock and Control Center can't be moved left of the divider.
        let suffix = identifier.dropFirst(identifierPrefix.count)
        guard !suffix.isEmpty, suffix != "clock", suffix != "controlcenter" else { return nil }
        return "id:" + identifier
    }

    static func name(description: String?, key: String) -> String {
        // Later segments carry live status, which would go stale in the panel.
        let first = description?
            .split(omittingEmptySubsequences: false) { ",，、،".contains($0) }
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let first, !first.isEmpty { return first }
        return suffix(of: key).capitalized
    }

    static func symbol(key: String, output: OutputDevice?) -> String {
        switch suffix(of: key).lowercased() {
        case "sound": soundSymbol(output)
        case "wifi": "wifi"
        case "battery": "battery.100"
        case "display", "displays": "display"
        case "screenmirroring", "screen-mirroring": "rectangle.on.rectangle"
        case "focusmode", "focus": "moon.fill"
        default: "switch.2"
        }
    }

    private static func suffix(of key: String) -> String {
        key.hasPrefix(keyPrefix) ? String(key.dropFirst(keyPrefix.count)) : key
    }

    private static func soundSymbol(_ output: OutputDevice?) -> String {
        let speaker = "speaker.wave.2.fill"
        guard let output, output.isBluetooth else { return speaker }
        // The model UID is "<product> <vendor>"; product IDs only mean something for Apple (4c).
        let model = output.modelUID?.lowercased().split(separator: " ") ?? []
        if model.count > 1, model[1] == "4c" {
            switch model[0] {
            case "2002", "200f": return "airpods"
            case "2013": return "airpods.gen3"
            case "2019", "201b": return "airpods.gen4"
            case "200e", "2014", "2024", "2027": return "airpods.pro"
            case "200a", "201f": return "airpods.max"
            default: break
            }
        }
        let name = output.name.lowercased()
        if name.contains("airpods max") { return "airpods.max" }
        if name.contains("airpods pro") { return "airpods.pro" }
        return name.contains("airpods") ? "airpods" : speaker
    }

    struct OutputDevice: Equatable, Sendable {
        var name: String
        var modelUID: String?
        var isBluetooth: Bool

        static func current() -> Self? {
            guard let device: AudioObjectID = value(
                kAudioHardwarePropertyDefaultOutputDevice,
                of: AudioObjectID(kAudioObjectSystemObject), initial: kAudioObjectUnknown
            ), device != kAudioObjectUnknown else { return nil }
            let transport: UInt32? = value(kAudioDevicePropertyTransportType, of: device, initial: 0)
            return Self(
                name: string(kAudioObjectPropertyName, of: device) ?? "",
                modelUID: string(kAudioDevicePropertyModelUID, of: device),
                isBluetooth: transport == kAudioDeviceTransportTypeBluetooth ||
                    transport == kAudioDeviceTransportTypeBluetoothLE
            )
        }

        private static func value<Value>(
            _ selector: AudioObjectPropertySelector, of object: AudioObjectID, initial: Value
        ) -> Value? {
            var address = AudioObjectPropertyAddress(
                mSelector: selector,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain)
            var result = initial
            var size = UInt32(MemoryLayout<Value>.size)
            let status = withUnsafeMutablePointer(to: &result) {
                AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
            }
            return status == noErr ? result : nil
        }

        private static func string(_ selector: AudioObjectPropertySelector, of object: AudioObjectID) -> String? {
            let result: CFString?? = value(selector, of: object, initial: CFString?.none)
            return (result ?? nil) as String?
        }
    }
}
