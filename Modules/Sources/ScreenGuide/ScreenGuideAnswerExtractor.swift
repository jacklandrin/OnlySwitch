/// Finds the text of the outermost object's "answer" in a JSON reply that is still arriving. Anything that is not
/// clearly inside that string is left out. The parsed reply stays authoritative; this only decides what may be shown early.
struct ScreenGuideAnswerExtractor: Equatable, Sendable {
    /// Decoded so far. Only grows.
    private(set) var answer = ""
    /// The closing quote has arrived.
    private(set) var isComplete = false

    private enum Text { case key, answer, other }
    private enum Place: Equatable {
        case preamble, beforeKey, beforeColon, beforeValue
        case inside(Text)
        /// A value that is not shown, `depth` levels below the outermost object.
        case skipping(depth: Int)
        /// Complete, or not JSON.
        case end
    }
    private enum Escape: Equatable { case none, begun, unicode(UInt32, digits: Int) }

    private var place = Place.preamble
    private var escape = Escape.none
    private var highSurrogate: UInt32?
    private var key = ""
    private var depth = 0

    mutating func append(_ piece: String) {
        // Scalars, because a quote followed by a combining mark is one `Character`.
        for scalar in piece.unicodeScalars where place != .end { consume(scalar) }
    }

    private mutating func consume(_ scalar: Unicode.Scalar) {
        if case let .inside(text) = place { return consume(scalar, in: text) }
        if [" ", "\n", "\r", "\t"].contains(scalar) { return }
        switch (place, scalar) {
        // Words or a code fence may come first, as the parser allows.
        case (.preamble, "{"): place = .beforeKey
        case (.preamble, _): break
        case (.beforeKey, "\""):
            key = ""
            place = .inside(.key)
        case (.beforeColon, ":"): place = .beforeValue
        case (.beforeValue, "\"") where key == "answer": place = .inside(.answer)
        case (.beforeValue, _):
            place = .skipping(depth: 0)
            consume(scalar)
        case let (.skipping(depth), "\""):
            self.depth = depth
            place = .inside(.other)
        case let (.skipping(depth), "{"), let (.skipping(depth), "["): place = .skipping(depth: depth + 1)
        case let (.skipping(depth), "}"), let (.skipping(depth), "]"): place = depth == 0 ? .end : .skipping(depth: depth - 1)
        case (.skipping(0), ","): place = .beforeKey
        case (.skipping, _): break
        default: place = .end
        }
    }

    private mutating func consume(_ scalar: Unicode.Scalar, in text: Text) {
        switch escape {
        case .none:
            if scalar == "\\" { escape = .begun; return }
            // Half of a pair is not text.
            guard highSurrogate == nil else { place = .end; return }
            if scalar == "\"" { close(text) } else { add(scalar, to: text) }
        case .begun:
            escape = .none
            if scalar == "u" { escape = .unicode(0, digits: 0); return }
            guard highSurrogate == nil, let decoded = Self.escapes[scalar] else { place = .end; return }
            add(decoded, to: text)
        case let .unicode(value, digits):
            guard scalar.isASCII, let digit = Character(scalar).hexDigitValue else { place = .end; return }
            let value = value << 4 | UInt32(digit)
            escape = digits == 3 ? .none : .unicode(value, digits: digits + 1)
            if digits == 3 { addUnit(value, to: text) }
        }
    }

    private static let escapes: [Unicode.Scalar: Unicode.Scalar] = [
        "\"": "\"", "\\": "\\", "/": "/", "b": "\u{8}", "f": "\u{C}", "n": "\n", "r": "\r", "t": "\t",
    ]

    /// `\u` escapes are UTF-16, so characters such as emoji come as two of them.
    private mutating func addUnit(_ unit: UInt32, to text: Text) {
        if let high = highSurrogate {
            highSurrogate = nil
            guard (0xDC00...0xDFFF).contains(unit),
                  let scalar = Unicode.Scalar(0x10000 + (high - 0xD800) << 10 + (unit - 0xDC00)) else { place = .end; return }
            add(scalar, to: text)
        } else if (0xD800...0xDBFF).contains(unit) {
            highSurrogate = unit
        } else if let scalar = Unicode.Scalar(unit) {
            add(scalar, to: text)
        } else {
            place = .end
        }
    }

    private mutating func add(_ scalar: Unicode.Scalar, to text: Text) {
        switch text {
        case .key: key.unicodeScalars.append(scalar)
        case .answer: answer.unicodeScalars.append(scalar)
        case .other: break
        }
    }

    private mutating func close(_ text: Text) {
        switch text {
        case .key: place = .beforeColon
        case .answer:
            isComplete = true
            place = .end
        case .other: place = .skipping(depth: depth)
        }
    }
}
