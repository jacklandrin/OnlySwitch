import Foundation

/// A step as the model wrote it. Nothing in it is trusted.
struct ScreenGuideModelStep: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case press(Int)
        case submit(Int)
        case setText(Int, text: String, inserts: Bool)
        case chooseMenu(Int)
        case scroll(Int, isUp: Bool?)
        case openApp(String)
        case quitApp(String)
        /// The label is empty when the model gave none.
        case click(ScreenGuidePoint, count: Int, label: String)
        case draw([[ScreenGuidePoint]])
        case done
        case cannot
        case delegate(ScreenGuideDelegateDraft)
    }

    var kind: Kind
    var reason = ""
    /// The model can only raise the risk.
    var isRisky = false
}

/// One complete line of a reply.
enum ScreenGuideActLine: Equatable, Sendable {
    case step(ScreenGuideModelStep)
    case needsPicture
}

/// Accepts exactly one JSON object of the known shape. Everything else stops the run.
enum ScreenGuideActStepParser {
    static let textLimit = 1000
    static let reasonLimit = 300
    static let labelLimit = 100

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
            // Small models also write {"step": "press", "element": 6}. It says the same and is read just as strictly.
            let isFlat = (try? outer.decode(String.self, forKey: Key(stringValue: "step"))) != nil
            guard isFlat || outer.allKeys.map(\.stringValue) == ["step"] else { throw ScreenGuideActEnd.badStep }
            let fields = isFlat ? outer : try outer.nestedContainer(keyedBy: Key.self, forKey: Key(stringValue: "step"))
            let typeKey = isFlat ? "step" : "type"
            func has(_ name: String) -> Bool { fields.contains(Key(stringValue: name)) }
            func text(_ name: String) throws -> String { try fields.decode(String.self, forKey: Key(stringValue: name)) }
            func element() throws -> Int { try fields.decode(Int.self, forKey: Key(stringValue: "element")) }

            var allowed: Set<String> = [typeKey, "reason", "risky"]
            let kind: ScreenGuideModelStep.Kind
            let type = try text(typeKey)
            switch type {
            case "press":
                allowed.insert("element")
                kind = .press(try element())
            case "submit":
                allowed.insert("element")
                kind = .submit(try element())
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
            case "open_app", "quit_app":
                allowed.insert("name")
                let name = try text("name").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty, name.unicodeScalars.count <= ScreenGuideAppRequest.nameLimit else { throw ScreenGuideActEnd.badStep }
                kind = type == "open_app" ? .openApp(name) : .quitApp(name)
            case "click":
                allowed.formUnion(["x", "y", "count", "label"])
                func number(_ name: String) throws -> Int { try fields.decode(Int.self, forKey: Key(stringValue: name)) }
                let count = has("count") ? try number("count") : 1
                let label = has("label") ? ScreenGuideVisibleText.line(
                    String(try text("label").unicodeScalars.prefix(ScreenGuideActStepParser.labelLimit))
                ) : ""
                guard ScreenGuidePointerLimits.clicks.contains(count) else { throw ScreenGuideActEnd.badStep }
                kind = .click(try Self.point(number("x"), number("y")), count: count, label: label)
            case "draw":
                allowed.insert("strokes")
                let strokes = try fields.decode([[[Int]]].self, forKey: Key(stringValue: "strokes"))
                guard ScreenGuidePointerLimits.strokes.contains(strokes.count),
                      strokes.allSatisfy({ ScreenGuidePointerLimits.pointsPerStroke.contains($0.count) }),
                      strokes.reduce(0, { $0 + $1.count }) <= ScreenGuidePointerLimits.points
                else { throw ScreenGuideActEnd.badStep }
                kind = .draw(try strokes.map { try $0.map { pair in
                    guard pair.count == 2 else { throw ScreenGuideActEnd.badStep }
                    return try Self.point(pair[0], pair[1])
                } })
            case "done": kind = .done
            case "cannot": kind = .cannot
            case "delegate":
                allowed.formUnion(["title", "task", "project"])
                guard let draft = ScreenGuideDelegateDraft(
                    title: try text("title"), task: try text("task"), project: has("project") ? try? text("project") : nil
                ) else { throw ScreenGuideActEnd.badStep }
                kind = .delegate(draft)
            default: throw ScreenGuideActEnd.badStep
            }
            guard Set(fields.allKeys.map(\.stringValue)).isSubset(of: allowed) else { throw ScreenGuideActEnd.badStep }
            step = ScreenGuideModelStep(
                kind: kind,
                reason: ScreenGuideVisibleText.line(
                    has("reason") ? String(try text("reason").unicodeScalars.prefix(ScreenGuideActStepParser.reasonLimit)) : ""
                ),
                isRisky: has("risky") ? try fields.decode(Bool.self, forKey: Key(stringValue: "risky")) : false
            )
        }

        private static func point(_ x: Int, _ y: Int) throws -> ScreenGuidePoint {
            guard ScreenGuidePointerLimits.coordinates.contains(x), ScreenGuidePointerLimits.coordinates.contains(y)
            else { throw ScreenGuideActEnd.badStep }
            return ScreenGuidePoint(x: x, y: y)
        }
    }

    static func parseLine(_ line: String) throws(ScreenGuideActEnd) -> ScreenGuideActLine {
        let object = decode([String: String].self, from: unfenced(line))
        return object == ["need": "screenshot"] ? .needsPicture : .step(try parse(line))
    }

    /// Many models wrap JSON in one code fence. That is the only decoration accepted.
    private static func unfenced(_ reply: String) -> String {
        var text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count > 6 {
            text = String(text.dropFirst(3).dropLast(3))
            if text.hasPrefix("json") { text.removeFirst(4) }
        }
        return text
    }

    static func parse(_ reply: String) throws(ScreenGuideActEnd) -> ScreenGuideModelStep {
        guard let step = decode(Wire.self, from: unfenced(reply))?.step else { throw .badStep }
        if case let .setText(_, text, _) = step.kind, !isTypeable(text) { throw .badStep }
        return step
    }

    /// Small models forget the quotes around a key or a brace. What is in the object is judged just the same. A comment could hide a part
    /// of it, so there may be none.
    private static func decode<Value: Decodable>(_ type: Value.Type, from text: String) -> Value? {
        if let value = try? JSONDecoder().decode(type, from: Data(text.utf8)) { return value }
        // One brace too few, but it can only mean one thing: {"step": "type": "draw", …}. It becomes the flat form.
        let text = text.replacing(/^\{\s*"step"\s*:\s*"type"\s*:/, with: #"{"step":"#)
        guard !text.contains("//"), !text.contains("/*") else { return nil }
        let lenient = JSONDecoder()
        lenient.allowsJSON5 = true
        return try? lenient.decode(type, from: Data(text.utf8))
    }

    /// Invisible characters could make the text differ from what the user reads. Joiners are part of emoji and scripts.
    private static func isTypeable(_ text: String) -> Bool {
        // Counted in scalars, because one visible character can carry any number of combining marks.
        text.unicodeScalars.count <= textLimit && text.unicodeScalars.allSatisfy { scalar in
            // The last two choose between the text and the emoji form of a character.
            if scalar.properties.isDefaultIgnorableCodePoint { return ["\u{200C}", "\u{200D}", "\u{FE0E}", "\u{FE0F}"].contains(scalar) }
            return switch scalar.properties.generalCategory {
            case .control: scalar == "\n" || scalar == "\t"
            case .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: false
            default: true
            }
        }
    }
}

public enum ScreenGuideVisibleText {
    /// Makes line breaks, tabs and everything invisible visible. A line break stays a line break as well.
    public static func text(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\n": result.append(contentsOf: "⏎\n".unicodeScalars)
            case "\t": result.append("⇥")
            case "\u{200C}": result.append(contentsOf: "‹ZWNJ›".unicodeScalars)
            // Part of an emoji.
            case "\u{200D}" where joins(previous), "\u{FE0E}" where joins(previous), "\u{FE0F}" where joins(previous): result.append(scalar)
            case "\u{200D}": result.append(contentsOf: "‹ZWJ›".unicodeScalars)
            case _ where isInvisible(scalar):
                result.append(contentsOf: "‹U+\(String(scalar.value, radix: 16, uppercase: true))›".unicodeScalars)
            default: result.append(scalar)
            }
            previous = scalar
        }
        return String(result)
    }

    /// For names and the model's sentences: one line, in the order in which it was written.
    public static func line(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.compactMap { scalar in
            if ["\u{200C}", "\u{200D}", "\u{FE0E}", "\u{FE0F}"].contains(scalar) { return scalar }
            switch scalar.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator: return " "
            default: return isInvisible(scalar) ? nil : scalar
            }
        }))
    }

    /// For an answer: the same, but its line breaks stay. Text that only grows gives a result that only grows.
    public static func paragraphs(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0 != "\r" }))
            .split(separator: "\n", omittingEmptySubsequences: false).map { line(String($0)) }.joined(separator: "\n")
    }

    private static func joins(_ previous: Unicode.Scalar?) -> Bool {
        previous.map { $0.properties.isEmoji && !$0.isASCII || $0 == "\u{FE0F}" } ?? false
    }

    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.isDefaultIgnorableCodePoint { return true }
        return [.control, .format, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
    }
}
