import Foundation

/// A step as the model wrote it. Nothing in it is trusted.
struct ScreenGuideModelStep: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case press(Int)
        case setText(Int, text: String, inserts: Bool)
        case chooseMenu(Int)
        case scroll(Int, isUp: Bool?)
        case done
        case cannot
    }

    var kind: Kind
    var reason = ""
    /// The model can only raise the risk.
    var isRisky = false
}

/// Accepts exactly one JSON object of the known shape. Everything else stops the run.
enum ScreenGuideActStepParser {
    static let textLimit = 1000
    static let reasonLimit = 300

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private struct Wire: Decodable {
        let step: ScreenGuideModelStep

        init(from decoder: any Decoder) throws {
            let outer = try decoder.container(keyedBy: Key.self)
            guard outer.allKeys.map(\.stringValue) == ["step"] else { throw ScreenGuideActEnd.badStep }
            let fields = try outer.nestedContainer(keyedBy: Key.self, forKey: Key(stringValue: "step"))
            func has(_ name: String) -> Bool { fields.contains(Key(stringValue: name)) }
            func text(_ name: String) throws -> String { try fields.decode(String.self, forKey: Key(stringValue: name)) }
            func element() throws -> Int { try fields.decode(Int.self, forKey: Key(stringValue: "element")) }

            var allowed: Set<String> = ["type", "reason", "risky"]
            let kind: ScreenGuideModelStep.Kind
            switch try text("type") {
            case "press":
                allowed.insert("element")
                kind = .press(try element())
            case "choose_menu":
                allowed.insert("element")
                kind = .chooseMenu(try element())
            case "set_text":
                allowed.formUnion(["element", "text", "mode"])
                let mode = try text("mode")
                guard ["replace", "insert"].contains(mode) else { throw ScreenGuideActEnd.badStep }
                kind = .setText(try element(), text: try text("text"), inserts: mode == "insert")
            case "scroll":
                allowed.formUnion(["element", "direction"])
                let direction = has("direction") ? try text("direction") : nil
                guard [nil, "up", "down"].contains(direction) else { throw ScreenGuideActEnd.badStep }
                kind = .scroll(try element(), isUp: direction.map { $0 == "up" })
            case "done": kind = .done
            case "cannot": kind = .cannot
            default: throw ScreenGuideActEnd.badStep
            }
            guard Set(fields.allKeys.map(\.stringValue)).isSubset(of: allowed) else { throw ScreenGuideActEnd.badStep }
            step = ScreenGuideModelStep(
                kind: kind,
                reason: has("reason") ? String(try text("reason").prefix(ScreenGuideActStepParser.reasonLimit)) : "",
                isRisky: has("risky") ? try fields.decode(Bool.self, forKey: Key(stringValue: "risky")) : false
            )
        }
    }

    static func parse(_ reply: String) throws(ScreenGuideActEnd) -> ScreenGuideModelStep {
        var text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        // Many models wrap JSON in one code fence. That is the only decoration accepted.
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count > 6 {
            text = String(text.dropFirst(3).dropLast(3))
            if text.hasPrefix("json") { text.removeFirst(4) }
        }
        guard let step = try? JSONDecoder().decode(Wire.self, from: Data(text.utf8)).step else { throw .badStep }
        if case let .setText(_, text, _) = step.kind, !isTypeable(text) { throw .badStep }
        return step
    }

    /// Invisible characters could make the text differ from what the user reads. Joiners are part of emoji and scripts.
    private static func isTypeable(_ text: String) -> Bool {
        text.count <= textLimit && text.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            case .control: scalar == "\n" || scalar == "\t"
            case .format: scalar == "\u{200C}" || scalar == "\u{200D}"
            case .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: false
            default: true
            }
        }
    }
}

public enum ScreenGuideVisibleText {
    /// Makes line breaks, tabs and joiners visible. A line break stays a line break as well.
    public static func text(_ text: String) -> String {
        text.replacingOccurrences(of: "\n", with: "⏎\n").replacingOccurrences(of: "\t", with: "⇥")
            .replacingOccurrences(of: "\u{200C}", with: "‹ZWNJ›")
    }
}
