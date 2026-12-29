import AppKit
import Testing
@testable import AppFeature

private let speaker = "speaker.wave.2.fill"

struct MenuBarSystemItemTests {
    private static let soundKey = "id:com.apple.menuextra.sound"

    private static func bluetooth(_ name: String, _ modelUID: String?) -> MenuBarSystemItem.OutputDevice {
        .init(name: name, modelUID: modelUID, isBluetooth: true)
    }

    @Test("Menu extras get a stable key", arguments: ["sound", "wifi", "battery"])
    func supportedKey(suffix: String) {
        let identifier = "com.apple.menuextra.\(suffix)"
        #expect(MenuBarSystemItem.key(identifier: identifier) == "id:\(identifier)")
    }

    @Test("Unrelated and permanently visible identifiers have no key", arguments: [
        nil, "", "com.apple.menuextra.", "com.example.sound",
        "com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"
    ] as [String?])
    func unsupportedKey(identifier: String?) {
        #expect(MenuBarSystemItem.key(identifier: identifier) == nil)
    }

    @Test("The name is the first segment of the description", arguments: [
        ("Sound", "Sound"),
        ("Wi‑Fi, connected, 3 bars", "Wi‑Fi"),
        ("声音，音量 50%", "声音"),
        ("サウンド、音量", "サウンド"),
        ("الصوت، ٥٠", "الصوت"),
        ("  Sound , 50%", "Sound"),
        (nil, "Sound"),
        ("", "Sound")
    ] as [(String?, String)])
    func name(description: String?, expected: String) {
        #expect(MenuBarSystemItem.name(description: description, key: Self.soundKey) == expected)
    }

    @Test("Renamed AirPods are recognized by their Apple product ID", arguments: [
        ("2002", "airpods"), ("200f", "airpods"),
        ("2013", "airpods.gen3"),
        ("2019", "airpods.gen4"), ("201b", "airpods.gen4"),
        ("200e", "airpods.pro"), ("2014", "airpods.pro"),
        ("2024", "airpods.pro"), ("2027", "airpods.pro"),
        ("200a", "airpods.max"), ("201f", "airpods.max")
    ])
    func symbolFromModel(product: String, expected: String) {
        let output = Self.bluetooth("My Headphones", "\(product) 4c")
        #expect(MenuBarSystemItem.symbol(key: Self.soundKey, output: output) == expected)
    }

    @Test("Without a known Apple model, the device name decides", arguments: [
        ("Bo's AirPods Max", nil, "airpods.max"),
        ("Bo's AirPods Pro", nil, "airpods.pro"),
        ("Bo's AirPods", nil, "airpods"),
        ("Bo's AirPods Pro", "ffff 4c", "airpods.pro"),
        // The product ID only means AirPods for Apple's vendor ID.
        ("Headphones", "2024 4d", speaker),
        ("Headphones", nil, speaker)
    ] as [(String, String?, String)])
    func symbolFromName(name: String, modelUID: String?, expected: String) {
        let output = Self.bluetooth(name, modelUID)
        #expect(MenuBarSystemItem.symbol(key: Self.soundKey, output: output) == expected)
    }

    @Test("Sound without a Bluetooth output is a speaker", arguments: [
        nil, MenuBarSystemItem.OutputDevice(name: "AirPods Pro", modelUID: "2024 4c", isBluetooth: false)
    ] as [MenuBarSystemItem.OutputDevice?])
    func symbolWithoutBluetooth(output: MenuBarSystemItem.OutputDevice?) {
        #expect(MenuBarSystemItem.symbol(key: Self.soundKey, output: output) == speaker)
    }

    @Test("Other items ignore the audio output", arguments: [
        ("wifi", "wifi"), ("battery", "battery.100"), ("unknown", "switch.2")
    ])
    func symbolForOtherItems(suffix: String, expected: String) {
        let output = Self.bluetooth("AirPods Pro", "2024 4c")
        #expect(MenuBarSystemItem.symbol(key: "id:com.apple.menuextra.\(suffix)", output: output) == expected)
    }

    // The mapping tests above pin the returned names to this list.
    @Test("Every mapped symbol exists", arguments: [
        "airpods", "airpods.gen3", "airpods.gen4", "airpods.pro", "airpods.max",
        speaker, "wifi", "battery.100", "switch.2"
    ])
    func symbolExists(symbol: String) {
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil)
    }
}

@MainActor
struct MenuBarSystemItemRowTests {
    private let sound = systemItem("sound", x: 10)
    private let wifi = systemItem("wifi", x: 20)
    private let app = appItem("app", pid: 2, x: 30)

    @Test("Only the menu bar agent's items are system items")
    func isSystem() {
        #expect(sound.isSystem)
        #expect(app.isSystem == false)
    }

    @Test("Merging keeps a hidden system item although its process was found")
    func mergeKeepsHiddenSystemItem() {
        #expect(MenuBarRowInventory.merge(fresh: [wifi], kept: [sound, wifi]) == [sound, wifi])
    }

    @Test("Merging still drops an app item missing from its found process")
    func mergeDropsRemovedAppItem() {
        let removed = appItem("removed", pid: app.pid, x: 5)
        #expect(MenuBarRowInventory.merge(fresh: [app], kept: [removed, sound]) == [sound, app])
    }

    @Test("A hidden system item survives rediscovery triggered by an app that quit")
    func hiddenSystemItemSurvivesRediscovery() async {
        let inventory = MenuBarRowInventory(client: MenuBarRowAX(
            discover: { [wifi] _, _, _ in [wifi] },
            activate: { _, _ in .unavailable },
            showMenu: { _, _ in .unavailable },
            // The app has quit and Wi-Fi is visible, so only Sound is hidden.
            hidden: { [sound] in $0.filter { $0 == sound } }
        ))
        inventory.publish([sound, app])
        #expect(await inventory.hidden(display: 1, allowed: ["visible"]) == [sound])
        #expect(inventory.items == [sound])
    }

    @Test("A visible system item found while nothing is hidden is never stored")
    func visibleSystemItemIsNotStored() async {
        let inventory = MenuBarRowInventory(client: MenuBarRowAX(
            discover: { [wifi] _, _, _ in [wifi] },
            activate: { _, _ in .unavailable },
            hidden: { _ in [] }
        ))
        #expect(await inventory.hidden(display: 1, allowed: ["visible"]).isEmpty)
        #expect(inventory.items.isEmpty)
    }

    @Test("System items of one process move independently")
    func moveSystemItems() throws {
        let items = [sound, wifi]
        let saved = try #require(MenuBarRowLayout.move(sound, direction: 1, in: items, saved: []))
        #expect(MenuBarRowLayout.ordered(items, saved: saved) == [wifi, sound])
    }
}

private func systemItem(_ suffix: String, x: CGFloat) -> MenuBarRowItem {
    MenuBarRowItem(
        bundle: MenuBarSystemItem.agentBundle, key: "id:com.apple.menuextra.\(suffix)", pid: 1,
        name: suffix, display: 1, captureFrame: CGRect(x: x, y: 0, width: 8, height: 24)
    )
}

private func appItem(_ key: String, pid: Int32, x: CGFloat) -> MenuBarRowItem {
    MenuBarRowItem(
        bundle: "bundle.app", key: key, pid: pid, name: key, display: 1,
        captureFrame: CGRect(x: x, y: 0, width: 8, height: 24)
    )
}
