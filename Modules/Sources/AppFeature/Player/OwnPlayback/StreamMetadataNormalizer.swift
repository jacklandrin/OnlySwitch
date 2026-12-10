import Foundation

/// Pure. The engine maps AVMetadataItem → Entry (identifier raw value and stringValue) so tests need no AVFoundation.
struct StreamMetadataNormalizer: Sendable {
    struct Entry: Sendable, Equatable {
        var identifier: String
        var value: String?
    }

    static let maximumLength = 256
    private static let preferredSuffixes = ["icy/StreamTitle", "common/title", "id3/TIT2"]
    private static let icyPrefix = "StreamTitle='"

    /// Order of preference: icy/StreamTitle, common title, id3 TIT2, then any other string. Returns nil when nothing usable.
    static func title(from groups: [[Entry]]) -> String? {
        let entries = groups.flatMap { $0 }
        for suffix in preferredSuffixes {
            for entry in entries where entry.identifier.hasSuffix(suffix) {
                if let raw = entry.value, let title = clean(raw) { return title }
            }
        }
        for entry in entries {
            if let raw = entry.value, let title = clean(raw) { return title }
        }
        return nil
    }

    static func clean(_ raw: String) -> String? {
        var scalars = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars {
            if scalar.properties.isWhitespace {
                scalars.append(" ")
            } else if scalar.properties.generalCategory != .control {
                scalars.append(scalar)
            }
        }
        var text = unwrapIcy(String(scalars))
        text = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard isUsable(text) else { return nil }
        let limited = String(text.prefix(maximumLength))
        return limited.trimmingCharacters(in: .whitespaces)
    }

    /// `StreamTitle='A - B';StreamUrl='';` → `A - B`. Inner apostrophes are kept.
    private static func unwrapIcy(_ text: String) -> String {
        guard text.lowercased().hasPrefix(icyPrefix.lowercased()) else { return text }
        let rest = text.dropFirst(icyPrefix.count)
        if let end = rest.range(of: "';StreamUrl=", options: .caseInsensitive) ?? rest.range(of: "';") {
            return String(rest[..<end.lowerBound])
        }
        return rest.hasSuffix("'") ? String(rest.dropLast()) : String(rest)
    }

    private static func isUsable(_ text: String) -> Bool {
        if text.allSatisfy({ "-–—".contains($0) || $0 == " " }) { return false }
        let lowered = text.lowercased()
        if lowered == "unknown" { return false }
        if (lowered.hasPrefix("http://") || lowered.hasPrefix("https://")) && !text.contains(" ") { return false }
        return true
    }
}
