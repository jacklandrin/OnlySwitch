import CoreGraphics
import Foundation

public enum ScreenGuideReplyParser {
    private struct Wire: Decodable {
        struct Box: Decodable { let x, y, width, height: Double }
        struct Target: Decodable {
            let label: String?
            let role: String?
            let confidence: String?
            let box: Box?
        }
        enum CodingKeys: CodingKey { case answer, target }

        let answer: String
        let target: Target?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            answer = try container.decode(String.self, forKey: .answer)
            // A malformed location must not cost the user the answer.
            target = try? container.decodeIfPresent(Target.self, forKey: .target)
        }
    }

    public static func parse(_ text: String) throws -> ScreenGuideReply {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ScreenGuideFailure.badReply }
        guard let start = trimmed.firstIndex(of: "{") else {
            return ScreenGuideReply(answer: String(trimmed.prefix(4000)), target: nil)
        }
        guard let end = trimmed.lastIndex(of: "}"), start < end,
              let wire = try? JSONDecoder().decode(Wire.self, from: Data(trimmed[start...end].utf8))
        else { throw ScreenGuideFailure.badReply }
        let answer = wire.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { throw ScreenGuideFailure.badReply }
        return ScreenGuideReply(answer: String(answer.prefix(4000)), target: wire.target.flatMap(hint))
    }

    private static func hint(_ target: Wire.Target) -> ScreenGuideTargetHint? {
        let label = String((target.label ?? "").prefix(200))
        guard !label.isEmpty || target.box != nil else { return nil }
        return ScreenGuideTargetHint(
            label: label, role: target.role,
            box: target.box.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) },
            isConfident: target.confidence?.lowercased() == "high"
        )
    }
}
