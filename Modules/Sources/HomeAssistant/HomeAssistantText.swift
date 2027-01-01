import Foundation

/// Text from Home Assistant is untrusted and shown to the user.
extension String {
    /// Without control characters and at most 255 long.
    var homeAssistantSanitized: String {
        let scalars = unicodeScalars.lazy.filter { $0.properties.generalCategory != .control }
        return String(String.UnicodeScalarView(scalars.prefix(255)))
    }

    /// An id as words: `living_room` becomes "Living Room".
    var homeAssistantReadable: String {
        split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}

enum HomeAssistantJSON {
    static func object(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    }

    static func data(_ object: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: object, options: [.fragmentsAllowed, .sortedKeys])
    }

    static func text(_ object: Any) -> String {
        data(object).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}

extension HomeAssistantEntity {
    /// A state without a translation, as shown: a number with a unit in the locale's notation, a timestamp as
    /// a date, everything else as Home Assistant sends it.
    func displayValue(_ value: String, locale: Locale, timeZone: TimeZone = .current) -> String {
        if attributes.deviceClass == "timestamp", let date = Self.timestamp(value) {
            var style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale)
            style.timeZone = timeZone
            return date.formatted(style)
        }
        guard let unit = attributes.unit else { return value }
        // Only plain decimals: `Double` also reads "nan" and hexadecimal numbers.
        guard value.wholeMatch(of: /-?[0-9]{1,15}(\.[0-9]{1,6})?/) != nil, let number = Double(value) else {
            return "\(value) \(unit)"
        }
        let decimals = value.split(separator: ".").dropFirst().first?.count ?? 0
        return "\(number.formatted(.number.precision(.fractionLength(decimals)).locale(locale))) \(unit)"
    }

    private static func timestamp(_ value: String) -> Date? {
        (try? Date(value, strategy: .iso8601))
            ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
