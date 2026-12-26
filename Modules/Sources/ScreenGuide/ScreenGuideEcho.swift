import Foundation

/// Finds out whether the microphone hears Skywalk's own voice. Nothing is assumed about a device: it has to show, while
/// something is played, that no more is heard than in silence.
public struct ScreenGuideEchoMeter: Equatable, Sendable {
    /// Levels are decibels below full scale, one per slice.
    public static let slice: Duration = .milliseconds(20)
    /// One and a half seconds of sound.
    static let window = 75
    private static let playing: Float = -45, silent: Float = -70
    /// The room answers for a moment.
    private static let quietSlices = 25
    private static let margin: Float = 8, alwaysQuiet: Float = -50
    private static let nothing: Float = -119

    /// Loudspeaker and microphone do not deliver at the same moment.
    private static let lag = 5

    public private(set) var isClean = false
    private var floor: Float = -60
    private var silentSlices = 0
    private var sincePlaying = Self.lag
    private var heard: [Float] = []

    public init() {}

    /// `heard` is what is left after the echo has been removed, nil where nothing could be heard. That proves nothing, and
    /// neither does the perfect silence of a microphone that is switched off.
    public mutating func add(played: Float, heard level: Float?) {
        sincePlaying = played > Self.playing ? 0 : sincePlaying + 1
        silentSlices = played < Self.silent ? silentSlices + 1 : 0
        guard let level, level > Self.nothing else { return }
        guard sincePlaying < Self.lag else {
            guard silentSlices > Self.quietSlices else { return }
            // Someone who speaks raises it only slowly.
            floor = min(max(floor + (level - floor) * (level < floor ? 0.2 : 0.005), -90), -45)
            return
        }
        heard.append(level)
        guard heard.count == Self.window else { return }
        // To be trusted, nearly all has to be quiet. Later, someone who begins to talk over it must not end the trust.
        isClean = !isLoud(heard.sorted()[isClean ? Self.window / 5 : Self.window * 4 / 5])
        heard = []
    }

    /// Clearly more than the room.
    public func isLoud(_ level: Float) -> Bool { level > max(floor + Self.margin, Self.alwaysQuiet) }

    public static func level(energy: Float, count: Int) -> Float {
        count == 0 || energy <= 0 ? -120 : max(10 * log10(energy / Float(count)), -120)
    }
}

/// Keeps Skywalk from answering itself, should its voice reach the recognizer. One per recording.
public struct ScreenGuideEchoFilter: Sendable {
    private var spoken: [String] = []

    public init() {}

    /// Whether `text` is Skywalk's own. `spoken` is what it says right now or said a moment ago, while the microphone was open.
    /// The recording may still hold it when that is over, so it is remembered. One or two words can then be an answer, such as
    /// one of the apps it named. "Stop" always counts: to fall silent for nothing does no harm.
    public mutating func isEcho(_ text: String, spoken now: String?, isSpeaking: Bool) -> Bool {
        if let now, !now.isEmpty, spoken.last != now { spoken = spoken.suffix(3) + [now] }
        guard !spoken.isEmpty else { return false }
        let heard = Self.words(text)
        guard !heard.isEmpty, isSpeaking || heard.count > 2, !ScreenGuideInstantCommand.isStop(text) else { return false }
        return Self.share(of: heard, in: Self.words(spoken.joined(separator: " "))) >= 0.6
    }

    /// Too much for a coincidence.
    public static func isTelling(_ text: String) -> Bool { words(text).count >= 3 }

    /// How much of it was said in the same order. Single words that merely occur do not count, unless there is just one.
    private static func share(of heard: [String], in spoken: [String]) -> Double {
        // The recognizer also reports the beginning of a word that is still being said.
        func isSame(_ index: Int, _ start: Int) -> Bool {
            heard[index] == spoken[start] || index == heard.count - 1 && spoken[start].hasPrefix(heard[index])
        }
        guard heard.count > 1 else { return spoken.indices.contains { isSame(0, $0) } ? 1 : 0 }
        var matched = 0, index = 0
        while index < heard.count {
            var longest = 0
            for start in spoken.indices {
                var length = 0
                while index + length < heard.count, start + length < spoken.count, isSame(index + length, start + length) { length += 1 }
                longest = max(longest, length)
            }
            if longest > 1 { matched += longest }
            index += max(longest, 1)
        }
        return Double(matched) / Double(heard.count)
    }

    /// Languages without spaces are compared character by character.
    private static func words(_ text: String) -> [String] {
        var result: [String] = [], word = ""
        for character in text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil) {
            let isLetter = character.isLetter || character.isNumber
            let standsAlone = isLetter && (character.unicodeScalars.first?.value ?? 0) >= 0x0E00 && !isHangul(character)
            if isLetter, !standsAlone { word.append(character); continue }
            if !word.isEmpty { result.append(word); word = "" }
            if standsAlone { result.append(String(character)) }
        }
        return word.isEmpty ? result : result + [word]
    }

    private static func isHangul(_ character: Character) -> Bool {
        character.unicodeScalars.first.map { (0xAC00...0xD7A3).contains($0.value) || (0x1100...0x11FF).contains($0.value) } ?? false
    }
}
