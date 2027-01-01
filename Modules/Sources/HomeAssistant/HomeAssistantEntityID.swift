import Foundation

/// A validated `domain.object_id`: lowercase letters, digits and underscores around exactly one dot,
/// at most 255 bytes.
public struct HomeAssistantEntityID: Hashable, Sendable {
    public let rawValue: String

    /// `nil` if the text is not a valid entity id.
    public init?(_ rawValue: String) {
        // First: a phone can send megabytes, and this runs on the main actor.
        guard rawValue.utf8.count <= 255 else { return nil }
        // Bytes, not characters: a letter range would also accept composed characters.
        let parts = rawValue.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        let allowed: (UInt8) -> Bool = {
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
                || $0 == UInt8(ascii: "_")
        }
        guard parts.count == 2,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(allowed) })
        else { return nil }
        self.rawValue = rawValue
    }

    /// The part before the dot.
    public var domain: String { String(rawValue.prefix { $0 != "." }) }
    /// The object id as words: `light.desk_lamp` becomes "Desk Lamp".
    public var readableName: String {
        let words = String(rawValue.drop { $0 != "." }.dropFirst()).homeAssistantReadable
        return words.isEmpty ? rawValue : words
    }
}
