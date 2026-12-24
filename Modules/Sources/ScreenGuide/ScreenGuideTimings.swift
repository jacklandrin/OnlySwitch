/// What took time in a question, a look or a step, in the order it usually happens.
public enum ScreenGuideTimedPart: String, CaseIterable, Sendable {
    case capture, firstText, reply, window, menus, stepCapture, perform, check, preview
}

/// Only durations and fixed names, so a whole summary may be logged in public.
public struct ScreenGuideTimings: Equatable, Sendable {
    private var durations: [ScreenGuideTimedPart: Duration] = [:]

    public init() {}

    /// Adds up when a part comes twice.
    public mutating func add(_ part: ScreenGuideTimedPart, _ duration: Duration) {
        durations[part, default: .zero] += duration
    }

    public subscript(part: ScreenGuideTimedPart) -> Duration? { durations[part] }

    /// "capture 120 ms, reply 3400 ms": whole milliseconds rounded down, always in the same order.
    public var summary: String {
        ScreenGuideTimedPart.allCases.compactMap { part in
            durations[part].map { duration in
                let (seconds, attoseconds) = duration.components
                return "\(part.rawValue) \(seconds * 1000 + attoseconds / 1_000_000_000_000_000) ms"
            }
        }
        .joined(separator: ", ")
    }
}

/// Time since the call, on any clock.
public func screenGuideStopwatch(_ clock: any Clock<Duration>) -> @Sendable () -> Duration {
    // Opens the existential: instants can only be compared with those of the same clock.
    func start(_ clock: some Clock<Duration>) -> @Sendable () -> Duration {
        let began = clock.now
        return { began.duration(to: clock.now) }
    }
    return start(clock)
}
