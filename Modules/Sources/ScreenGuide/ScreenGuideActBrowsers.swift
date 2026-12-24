import Foundation

/// A web browser's menus name pages from history and bookmarks, which can be private. So for the browsers known here
/// an observation holds no menu commands at all: nothing from a menu is sent, and none can be chosen.
/// In them every step that changes something is confirmed, too; see `runsUnattended`.
/// The list is closed. A browser that is missing from it is treated like any other app.
public extension ScreenGuideActPolicy {
    static func listsMenus(bundleID: String?) -> Bool { !isBrowserOrUnknown(bundleID: bundleID) }

    /// An app that cannot be identified is treated like a browser.
    static func isBrowserOrUnknown(bundleID: String?) -> Bool {
        guard let id = bundleID?.lowercased(), !id.isEmpty else { return true }
        return browserPrefixes.contains { id == $0 || id.hasPrefix($0 + ".") } || browserFamilies.contains { id.hasPrefix($0) }
    }

    /// An identifier, or anything below it: channels and web apps.
    private static var browserPrefixes: [String] {
        [
            "com.apple.safari", "com.apple.safaritechnologypreview", "com.google.chrome", "org.chromium.chromium",
            "com.microsoft.edgemac", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
            "org.mozilla.librewolf", "net.waterfox.waterfox", "com.brave.browser", "company.thebrowser.browser",
            "company.thebrowser.dia", "com.vivaldi.vivaldi", "com.kagi.kagimacos", "com.duckduckgo.macos.browser",
            "org.torproject.torbrowser", "app.zen-browser.zen", "ai.perplexity.comet", "com.openai.atlas",
            "ru.yandex.desktop.yandex-browser",
        ]
    }
    /// Identifiers that go on without a dot, such as OperaGX.
    private static var browserFamilies: [String] { ["com.operasoftware."] }
}
