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
        struct Action: Decodable { let id: String; let on: Bool }
        /// One malformed action must not cost the others.
        struct Lenient: Decodable {
            let action: Action?
            init(from decoder: any Decoder) { action = try? Action(from: decoder) }
        }
        enum CodingKeys: CodingKey { case answer, target, actions, act }

        let answer: String
        let target: Target?
        let actions: [Action]
        let act: Bool

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            answer = try container.decode(String.self, forKey: .answer)
            // A malformed location must not cost the user the answer.
            target = try? container.decodeIfPresent(Target.self, forKey: .target)
            actions = ((try? container.decodeIfPresent([Lenient].self, forKey: .actions)) ?? [])?.compactMap(\.action) ?? []
            act = (try? container.decodeIfPresent(Bool.self, forKey: .act)) == true
        }
    }

    public static func parse(_ text: String) throws -> ScreenGuideReply {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ScreenGuideFailure.badReply }
        guard let start = trimmed.firstIndex(of: "{") else {
            let answer = answer(trimmed)
            guard !answer.isEmpty else { throw ScreenGuideFailure.badReply }
            return ScreenGuideReply(answer: answer, target: nil)
        }
        guard let end = trimmed.lastIndex(of: "}"), start < end,
              let wire = try? JSONDecoder().decode(Wire.self, from: Data(trimmed[start...end].utf8))
        else { throw ScreenGuideFailure.badReply }
        let answer = answer(wire.answer)
        guard !answer.isEmpty else { throw ScreenGuideFailure.badReply }
        return ScreenGuideReply(
            answer: answer, target: wire.target.flatMap(hint),
            actions: wire.actions.map { ScreenGuideActionProposal(id: $0.id, isOn: $0.on) },
            offersAct: wire.act
        )
    }

    /// What is shown of an answer that is still arriving. Only grows, and starts like the final answer.
    static func partialAnswer(_ text: String) -> String {
        String(ScreenGuideVisibleText.paragraphs(text).drop(while: \.isWhitespace).prefix(answerLimit))
    }

    private static func answer(_ text: String) -> String {
        partialAnswer(text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let answerLimit = 4000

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
