import Foundation

/// Submitting a field, which people do with Return. It is one Accessibility action of the field, never a key.
extension ScreenGuideElementFacts {
    static let submitAction = "AXConfirm"

    /// Only with a text that can be shown to the user first. A field that would run its text as a script is never submitted.
    var canSubmit: Bool {
        guard takesSubmit, !isDisabled, let value, !Self.compact(value).isEmpty else { return false }
        return !Self.scripts.contains { Self.compact(value).hasPrefix($0) }
    }

    /// Whether the field knows the action at all, also while it is empty.
    var takesSubmit: Bool { isText && role != "AXTextArea" && actions.contains(Self.submitAction) }

    /// Submitting it searches or opens a page. Every other field may belong to a form or a conversation.
    var isSearchField: Bool { subrole == "AXSearchField" || identifier == "WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD" }

    /// An address such as "facetime:…" hands over to another app. "site:example.com" is a search and "localhost:80" a server.
    var opensOtherScheme: Bool {
        guard let value, let match = ScreenGuideRiskWords.fold(value).trimmingCharacters(in: .whitespacesAndNewlines)
            .firstMatch(of: /^([a-z][a-z0-9+.\-]*):(\S.*)/.dotMatchesNewlines()) else { return false }
        let scheme = String(match.1)
        if Self.harmless.contains(scheme) { return false }
        return Self.numbers.contains(scheme) || match.2.firstMatch(of: /^[0-9]+(\/|$)/) == nil
    }

    private static let scripts = ["javascript:", "vbscript:", "data:"]
    /// The web, and what search engines understand.
    private static let harmless: Set<String> = [
        "http", "https", "site", "intitle", "allintitle", "inurl", "allinurl", "intext", "allintext", "filetype", "ext", "define", "related",
        "cache", "before", "after", "from", "to", "subject", "kind", "name", "artist", "album", "date", "type", "is", "in", "has",
    ]
    /// A number after these is no port.
    private static let numbers: Set<String> = ["tel", "sms", "facetime", "facetime-audio", "imessage", "callto", "sip", "skype"]

    /// Spaces and invisible characters could hide how it begins.
    private static func compact(_ text: String) -> String {
        ScreenGuideRiskWords.fold(text).filter { !$0.isWhitespace && !$0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } }
    }
}
