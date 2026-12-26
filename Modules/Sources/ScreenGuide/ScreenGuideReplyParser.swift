import CoreGraphics
import Foundation

/// A location as the model writes it.
struct ScreenGuideTargetWire: Decodable {
    struct Box: Decodable { let x, y, width, height: Double }
    let label: String?
    let role: String?
    let confidence: String?
    let box: Box?

    var hint: ScreenGuideTargetHint? {
        let label = String((label ?? "").prefix(200))
        guard !label.isEmpty || box != nil else { return nil }
        return ScreenGuideTargetHint(
            label: label, role: role, box: box.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) },
            isConfident: confidence?.lowercased() == "high"
        )
    }
}

public enum ScreenGuideReplyParser {
    private struct Wire: Decodable {
        struct Action: Decodable { let id: String; let on: Bool }
        /// One malformed action must not cost the others.
        struct Lenient: Decodable {
            let action: Action?
            init(from decoder: any Decoder) { action = try? Action(from: decoder) }
        }
        struct App: Decodable {
            let action, name: String
            var request: ScreenGuideAppRequest? {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let operation = ScreenGuideAppRequest.Operation(rawValue: action), !name.isEmpty,
                      name.count <= ScreenGuideAppRequest.nameLimit else { return nil }
                return ScreenGuideAppRequest(operation: operation, name: name)
            }
        }
        enum CodingKeys: String, CodingKey {
            case answer, target, actions, act, teach, app
            case startApp = "start_app"
            case continues = "continue"
            case memory
            case memoryIDs = "memory_ids"
            case delegate
        }

        let answer: String
        let target: ScreenGuideTargetWire?
        let actions: [Action]
        let act: Bool
        let teach: Bool
        let continues: Bool
        let memory: ScreenGuideMemoryRequest?
        let app: App?
        let startApp: String?
        let delegate: ScreenGuideDelegateDraft?

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            answer = try container.decode(String.self, forKey: .answer)
            // A malformed location must not cost the user the answer.
            target = try? container.decodeIfPresent(ScreenGuideTargetWire.self, forKey: .target)
            actions = ((try? container.decodeIfPresent([Lenient].self, forKey: .actions)) ?? [])?.compactMap(\.action) ?? []
            act = (try? container.decodeIfPresent(Bool.self, forKey: .act)) == true
            teach = (try? container.decodeIfPresent(Bool.self, forKey: .teach)) == true
            continues = (try? container.decodeIfPresent(Bool.self, forKey: .continues)) == true
            let kind = ((try? container.decodeIfPresent(String.self, forKey: .memory)) ?? nil).flatMap(ScreenGuideMemoryRequest.Kind.init)
            let ids = ((try? container.decodeIfPresent([Int].self, forKey: .memoryIDs)) ?? nil) ?? []
            memory = kind.map { ScreenGuideMemoryRequest(kind: $0, ids: ids) }
            app = try? container.decodeIfPresent(App.self, forKey: .app)
            delegate = (try? container.decodeIfPresent(ScreenGuideDelegateDraft.self, forKey: .delegate)) ?? nil
            let name = (try? container.decodeIfPresent(String.self, forKey: .startApp))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            startApp = name.isEmpty || name.unicodeScalars.count > ScreenGuideAppRequest.nameLimit ? nil : name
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
            answer: answer, target: wire.target?.hint,
            actions: wire.actions.map { ScreenGuideActionProposal(id: $0.id, isOn: $0.on) },
            offersAct: wire.act, offersTeach: wire.teach, app: wire.app?.request, startApp: wire.startApp, continues: wire.continues, memory: wire.memory,
            delegate: wire.delegate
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
}
