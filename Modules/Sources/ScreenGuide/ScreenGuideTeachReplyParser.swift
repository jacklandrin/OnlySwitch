import CoreGraphics
import Foundation

/// The next step as the model wrote it. Nothing in it is trusted.
public struct ScreenGuideTeachProposal: Equatable, Sendable {
    public var instruction: String
    /// The title of a menu in the menu bar, which the picture does not show.
    public var menu: String?
    public var target: ScreenGuideTargetHint?

    public init(instruction: String, menu: String? = nil, target: ScreenGuideTargetHint? = nil) {
        self.instruction = instruction; self.menu = menu; self.target = target
    }
}

enum ScreenGuideTeachReply: Equatable, Sendable {
    case step(ScreenGuideTeachProposal)
    case end(ScreenGuideTeachEnd)
}

enum ScreenGuideTeachReplyParser {
    static let instructionLimit = 400

    private struct Wire: Decodable {
        enum CodingKeys: CodingKey { case step, done, cannot, menu, target }
        let step, done, cannot, menu: String?
        let target: ScreenGuideTargetWire?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            step = try container.decodeIfPresent(String.self, forKey: .step)
            done = try container.decodeIfPresent(String.self, forKey: .done)
            cannot = try container.decodeIfPresent(String.self, forKey: .cannot)
            // A malformed location must not cost the user the instruction.
            menu = (try? container.decodeIfPresent(String.self, forKey: .menu)) ?? nil
            target = (try? container.decodeIfPresent(ScreenGuideTargetWire.self, forKey: .target)) ?? nil
        }
    }

    static func parse(_ reply: String) throws(ScreenGuideFailure) -> ScreenGuideTeachReply {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let wire = try? JSONDecoder().decode(Wire.self, from: Data(reply[start...end].utf8)) else { throw .badReply }
        switch (wire.step.map(text), wire.done, wire.cannot) {
        case let (step?, nil, nil) where !step.isEmpty:
            let menu = text(wire.menu ?? "")
            return .step(ScreenGuideTeachProposal(instruction: step, menu: menu.isEmpty ? nil : menu, target: wire.target?.hint))
        case let (nil, done?, nil): return .end(.done(text(done)))
        case let (nil, nil, cannot?): return .end(.cannot(text(cannot)))
        default: throw .badReply
        }
    }

    private static func text(_ text: String) -> String {
        ScreenGuideVisibleText.line(String(text.unicodeScalars.prefix(instructionLimit))).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
