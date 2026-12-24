import Foundation

/// Divides a reply into lines while it arrives. A JSON object written over several lines is one item. It repairs
/// nothing: whatever is wrong with an item is left for the parser.
///
/// A line is handed out only once its line break has arrived, never at a closing brace, because rubbish may follow.
struct ScreenGuideActLineSplitter {
    private var line = String.UnicodeScalarView()
    private var depth = 0
    private var isInString = false
    private var isEscaped = false
    private var isFirst = true
    private var isFenced = false

    /// Counted in scalars, so it does not matter where the network divided the text.
    mutating func append(_ piece: String) -> [String] {
        var items: [String] = []
        for scalar in piece.unicodeScalars {
            if scalar == "\n", depth == 0 {
                if let item = take() { items.append(item) }
                continue
            }
            line.append(scalar)
            if isEscaped {
                isEscaped = false
            } else if isInString {
                if scalar == "\\" { isEscaped = true } else if scalar == "\"" { isInString = false }
            } else if scalar == "{" {
                depth += 1
            } else if depth > 0 {
                // Outside an object, a quote opens nothing.
                if scalar == "\"" { isInString = true } else if scalar == "}" { depth -= 1 }
            }
        }
        return items
    }

    /// The reply ended normally, so what is left is a line too.
    mutating func finish() -> [String] {
        let item = take()
        depth = 0
        isInString = false
        isEscaped = false
        return item.map { [$0] } ?? []
    }

    /// Nil for a blank line and for the one code fence around a reply.
    private mutating func take() -> String? {
        var item = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
        line = String.UnicodeScalarView()
        guard !item.isEmpty else { return nil }
        if isFirst {
            // A sentence may stand before the fence.
            isFirst = !item.contains("{") && !item.hasPrefix("```")
            if item == "```" || item == "```json" {
                isFenced = true
                return nil
            }
            // A fence on the same line as the object.
            if item.hasPrefix("```") {
                var rest = item.dropFirst(3)
                if rest.hasPrefix("json") { rest = rest.dropFirst(4) }
                let object = rest.trimmingCharacters(in: .whitespaces)
                if object.hasPrefix("{") {
                    isFenced = true
                    item = object
                }
            }
        }
        guard isFenced else { return item }
        if item == "```" {
            isFenced = false
            return nil
        }
        if item.hasSuffix("```") {
            let object = String(item.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
            if object.hasSuffix("}") {
                isFenced = false
                return object
            }
        }
        return item
    }
}
