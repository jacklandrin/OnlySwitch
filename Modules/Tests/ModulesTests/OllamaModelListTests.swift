import Foundation
import Testing
@testable import OnlyAgent

struct OllamaModelListTests {
    private struct Unreachable: Error {}

    @Test
    func liveListWinsAndRefreshesCache() async {
        let cached = [OllamaTag(ProviderModel(model: "qwen3.8:27b"))]
        let saved = LockedBox<[OllamaTag]?>(nil)

        let names = await OllamaModelList.load(
            fetch: { [ProviderModel(model: "qwen4:latest"), ProviderModel(model: "qwen3.8:27b")] },
            cached: cached,
            save: { saved.value = $0 }
        )

        #expect(names == ["qwen4:latest", "qwen3.8:27b"])
        #expect(saved.value?.map(\.model) == ["qwen4:latest", "qwen3.8:27b"])
    }

    @Test
    func unreachableOllamaFallsBackToCache() async {
        let cached = [OllamaTag(ProviderModel(model: "qwen3.8:27b"))]
        let saved = LockedBox<[OllamaTag]?>(nil)

        let names = await OllamaModelList.load(
            fetch: { throw Unreachable() },
            cached: cached,
            save: { saved.value = $0 }
        )

        #expect(names == ["qwen3.8:27b"])
        #expect(saved.value == nil)
    }
}

private final class LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
