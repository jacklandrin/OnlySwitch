import Foundation

/// Deterministic UUIDs for playback tests: the n-th call returns `SequentialUUIDs.id(n)`.
final class SequentialUUIDs: @unchecked Sendable {
    private let next = TestMutex(0)

    static func id(_ index: Int) -> UUID {
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!
    }

    /// Pass as `makeID:`.
    var generator: @Sendable () -> UUID {
        { [next] in
            let index = next.withLock { value -> Int in
                defer { value += 1 }
                return value
            }
            return Self.id(index)
        }
    }
}
