import ComposableArchitecture
import Foundation
import Testing
@testable import OnlyAgent

/// A user could neither choose a model on the Model Providers page nor get a key to stay or work.
@MainActor
struct ModelProviderSettingsTests {
    @available(macOS 26.0, *)
    @Test func aModelCanBeChosenInTheList() async {
        let current = Shared<CurrentAIModel?>(value: nil)
        let store = TestStore(initialState: ProviderModelListFeature.State(provider: .gemini, current: current)) { ProviderModelListFeature() }
        #expect(!store.state.isCurrent("gemini-3.8-flash"))
        await store.send(.modelTapped("gemini-3.8-flash")) {
            $0.$current.withLock { $0 = CurrentAIModel(provider: "gemini", model: "gemini-3.8-flash") }
        }
        #expect(store.state.isCurrent("gemini-3.8-flash") && current.wrappedValue?.modelProvider == .gemini)
    }

    @available(macOS 26.0, *)
    @Test func aKeyIsKeptWithoutPressingCheck() async {
        let key = Shared(value: ""), host = Shared(value: "api.openai.com")
        let store = TestStore(initialState: OpenAISettingReducer.State()) { OpenAISettingReducer(apiKey: key, host: host) }
        await store.send(.binding(.set(\.apiKey, " sk-1\n"))) { $0.apiKey = " sk-1\n" }
        #expect(key.wrappedValue == "sk-1")
        await store.send(.binding(.set(\.host, " api.deepseek.com "))) { $0.host = " api.deepseek.com " }
        // Requests carry the key, so half an address is not used.
        #expect(host.wrappedValue == "api.openai.com")
        await store.send(.hostEntered)
        #expect(host.wrappedValue == "api.deepseek.com")
        // Emptying the field removes the key.
        await store.send(.binding(.set(\.apiKey, ""))) { $0.apiKey = "" }
        #expect(key.wrappedValue == "")

        let gemini = Shared(value: ""), claude = Shared(value: "")
        let geminiStore = TestStore(initialState: GeminiSettingReducer.State()) { GeminiSettingReducer(apiKey: gemini) }
        await geminiStore.send(.binding(.set(\.apiKey, "g"))) { $0.apiKey = "g" }
        let claudeStore = TestStore(initialState: ClaudeSettingReducer.State()) { ClaudeSettingReducer(apiKey: claude) }
        await claudeStore.send(.binding(.set(\.apiKey, "c"))) { $0.apiKey = "c" }
        #expect(gemini.wrappedValue == "g" && claude.wrappedValue == "c")
    }

    @available(macOS 26.0, *)
    @Test func checkingTellsWhyAndLoadsTheModelsOfThatHost() async {
        let answer = LockIsolated<ModelRequestFailure?>(.usageLimitReached)
        let store = TestStore(initialState: OpenAISettingReducer.State()) {
            OpenAISettingReducer(apiKey: Shared(value: "sk-1"), host: Shared(value: "api.deepseek.com"))
        } withDependencies: {
            $0.modelProviderService.test = { _ in answer.value }
            $0.modelProviderService.models = { _ in [ProviderModel(model: "deepseek-chat")] }
        }
        await store.send(.check) { $0.check = .running }
        await store.receive(\.checked) { $0.check = .failed(.usageLimitReached) }
        await store.receive(\.getModels) { $0.models = ["deepseek-chat"] }
        answer.setValue(nil)
        await store.send(.check) { $0.check = .running }
        await store.receive(\.checked) { $0.check = .passed }
        await store.receive(\.getModels)
        // The result was about the old key.
        await store.send(.binding(.set(\.apiKey, "sk-2"))) { $0.apiKey = "sk-2"; $0.check = nil }
    }

    /// What is typed while a check is under way must not get its result.
    @available(macOS 26.0, *)
    @Test func aCheckOfAnOldKeyIsForgotten() async {
        let store = TestStore(initialState: GeminiSettingReducer.State()) { GeminiSettingReducer(apiKey: Shared(value: "")) } withDependencies: {
            $0.modelProviderService.test = { _ in try? await Task.never(); return nil }
        }
        await store.send(.check) { $0.check = .running }
        await store.send(.binding(.set(\.apiKey, "new"))) { $0.apiKey = "new"; $0.check = nil }
    }
}

extension ModelProviderSettingsTests {
    @available(macOS 26.0, *)
    @Test func ollamaIsAskedAgainAtANewAddressAndSaysWhatIsWrong() async {
        let clock = TestClock(), hosts = LockIsolated<[String]>([])
        let store = TestStore(initialState: OllamaSettingReducer.State()) { OllamaSettingReducer() } withDependencies: {
            $0.continuousClock = clock
            $0.modelProviderService.setAPIKey = { _, _, host in hosts.withValue { $0.append(host) } }
            $0.modelProviderService.models = { _ in throw ModelRequestFailure.other }
        }
        store.exhaustivity = .off
        await store.send(.binding(.set(\.host, " localhost:1 ")))
        #expect(hosts.value == ["localhost:1"] && store.state.problem == nil)
        await clock.advance(by: .milliseconds(600))
        await store.receive(\.finishFetching)
        #expect(store.state.problem == .unreachable)
        store.dependencies.modelProviderService.models = { _ in [] }
        await store.send(.refresh)
        await store.receive(\.finishFetching)
        #expect(store.state.problem == .noModels)
    }

    @available(macOS 26.0, *)
    @Test(arguments: [("localhost:11434", "http://localhost:11434"), ("http://localhost:11434/api/", "http://localhost:11434"),
                      ("192.168.1.5:11434\n", "http://192.168.1.5:11434"), ("https://ollama.example/v1", "https://ollama.example"), ("", "http://localhost:11434")])
    func ollamaAddressesAreCompleted(host: String, expected: String) {
        #expect(OllamaLive.url(host).absoluteString == expected)
    }

    @available(macOS 26.0, *)
    @Test func theTextsAreTranslated() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("Localization/Localizable.xcstrings"))
        let catalog = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let languages = ["cs", "de", "en", "es", "fil", "fr", "hr", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "sk", "so", "tr", "uk", "zh-Hans", "zh-Hant"]
        for key in ModelKeyCheck.texts + [ProviderModelList.hint, OpenAISettingView.hostHint] + OllamaSettingReducer.Problem.allCases.map(\.rawValue) {
            let entry = try #require(strings[key]?["localizations"] as? [String: [String: Any]], "Missing: \(key)")
            for language in languages {
                let unit = try #require(entry[language]?["stringUnit"] as? [String: String], "Missing \(language): \(key)")
                #expect(unit["state"] == "translated" && unit["value"]?.isEmpty == false)
            }
        }
    }
}

/// A keychain that refuses.
private struct RefusingKey: SharedKey {
    struct Refused: Error {}
    var id: String { "refusing" }
    func load(context: LoadContext<String>, continuation: LoadContinuation<String>) { continuation.resumeReturningInitialValue() }
    func subscribe(context: LoadContext<String>, subscriber: SharedSubscriber<String>) -> SharedSubscription { SharedSubscription {} }
    func save(_ value: String, context: SaveContext, continuation: SaveContinuation) { continuation.resume(throwing: Refused()) }
}

extension ModelProviderSettingsTests {
    @available(macOS 26.0, *)
    @Test func checkingDoesNotHideThatTheKeyIsNotKept() async {
        let key = Shared(wrappedValue: "", RefusingKey())
        let store = TestStore(initialState: GeminiSettingReducer.State()) { GeminiSettingReducer(apiKey: key) }
        await withKnownIssue(isIntermittent: true) {
            await store.send(.binding(.set(\.apiKey, "k"))) { $0.apiKey = "k"; $0.check = .notSaved }
            await store.send(.check)
        }
        #expect(store.state.check == .notSaved)
    }

    /// A slow answer of the service before must not become the list of the new one.
    @available(macOS 26.0, *)
    @Test func theModelsOfAnotherHostAreDropped() async {
        let store = TestStore(initialState: OpenAISettingReducer.State()) {
            OpenAISettingReducer(apiKey: Shared(value: "sk"), host: Shared(value: "slow.example"))
        } withDependencies: {
            $0.modelProviderService.models = { _ in try await Task.never() }
        }
        await store.send(.appear) { $0.apiKey = "sk"; $0.host = "slow.example" }
        await store.send(.binding(.set(\.host, "api.deepseek.com"))) { $0.host = "api.deepseek.com" }
        await store.send(.hostEntered)
        store.dependencies.modelProviderService.models = { _ in [ProviderModel(model: "gpt")] }
        await store.send(.binding(.set(\.host, "api.openai.com"))) { $0.host = "api.openai.com" }
        await store.send(.hostEntered)
        await store.receive(\.getModels) { $0.models = ["gpt"] }
        await store.send(.binding(.set(\.host, "x"))) { $0.host = "x"; $0.models = [] }
    }
}

struct OpenAIAddressTests {
    @Test(arguments: [
        ("", "https://api.openai.com/v1"), ("api.openai.com", "https://api.openai.com/v1"), ("https://api.openai.com/", "https://api.openai.com/v1"),
        ("api.deepseek.com", "https://api.deepseek.com/v1"), ("https://api.deepseek.com/v1/chat/completions", "https://api.deepseek.com/v1"),
        ("openrouter.ai", "https://openrouter.ai/api/v1"), ("https://openrouter.ai/api/v1/", "https://openrouter.ai/api/v1"),
        ("openrouter.ai/api", "https://openrouter.ai/api/v1"), ("http://localhost:1234", "http://localhost:1234/v1"),
        ("api.trustedrouter.com", "https://api.trustedrouter.com/v1"), ("https://api.trustedrouter.com/v1/", "https://api.trustedrouter.com/v1"),
        ("api.martllm.com", "https://api.martllm.com/v1"), ("https://api.martllm.com/v1/chat/completions", "https://api.martllm.com/v1"),
        ("https://ark.example/api/v3", "https://ark.example/api/v3"), ("https://g.example/v1beta/openai", "https://g.example/v1beta/openai"),
        ("v1.example.com", "https://v1.example.com/v1"),
    ])
    func addressesAreCompleted(host: String, expected: String) {
        #expect(OpenAIAddress.base(host) == expected)
    }

    private func answer(_ status: Int, _ body: String, seen: LockIsolated<[URLRequest]>) -> OpenAICompatibleServer {
        OpenAICompatibleServer { request in
            seen.withValue { $0.append(request) }
            return (Data(body.utf8), status)
        }
    }

    @Test func modelsComeFromTheServer() async throws {
        let seen = LockIsolated<[URLRequest]>([])
        let models = try await answer(200, #"{"data":[{"id":"b","x":1},{"id":"a"}]}"#, seen: seen).models(host: "api.deepseek.com", key: "sk")
        #expect(models == ["a", "b"])
        #expect(seen.value.first?.url?.absoluteString == "https://api.deepseek.com/v1/models")
        #expect(seen.value.first?.value(forHTTPHeaderField: "Authorization") == "Bearer sk")
    }

    @Test func otherProvidersIgnoreNonStringModelTypes() async throws {
        let body = #"{"data":[{"id":"b","type":{"name":"chat"}},{"id":"a","type":2},{"id":"c","type":[]}]}"#
        let server = OpenAICompatibleServer { _ in (Data(body.utf8), 200) }
        let models = try await server.models(host: "other.example", key: "sk")
        #expect(models == ["a", "b", "c"])
    }

    @Test func aServiceWithoutAListIsNotAWrongKey() async throws {
        #expect(try await answer(404, "", seen: LockIsolated([])).models(host: "x.example", key: "sk").isEmpty)
        await #expect(throws: ModelRequestFailure.missingCredentials) {
            try await answer(401, "", seen: LockIsolated([])).models(host: "x.example", key: "sk")
        }
    }

    /// OpenRouter, TrustedRouter and AI/ML API tell their models to anyone, so they say nothing about the key.
    @Test(arguments: [
        ("openrouter.ai", "https://openrouter.ai/api/v1/key"), ("api.trustedrouter.com", "https://api.trustedrouter.com/v1/key"),
        ("api.aimlapi.com", "https://api.aimlapi.com/v1/key"), ("https://API.aimlapi.com/v1/", "https://API.aimlapi.com/v1/key"),
    ])
    func routersAreAskedAboutTheKeyItself(host: String, expected: String) async throws {
        let seen = LockIsolated<[URLRequest]>([])
        try await answer(200, "{}", seen: seen).check(host: host, key: "sk")
        #expect(seen.value.map { $0.url?.absoluteString } == [expected])
    }

    /// MartLLM refuses a wrong key on its model list, so the list is the check.
    @Test func martLLMIsCheckedWithItsModelList() async throws {
        let seen = LockIsolated<[URLRequest]>([])
        try await answer(200, #"{"data":[]}"#, seen: seen).check(host: "api.martllm.com", key: "sk")
        #expect(seen.value.map { $0.url?.absoluteString } == ["https://api.martllm.com/v1/models"])
        await #expect(throws: ModelRequestFailure.missingCredentials) {
            try await answer(401, #"{"error":{"code":"invalid_api_key"}}"#, seen: LockIsolated([])).check(host: "api.martllm.com", key: "sk")
        }
    }

    /// AI/ML API also lists image, video and speech models, which do not answer at /chat/completions.
    @Test func aimlapiListsOnlyItsChatModels() async throws {
        let body = #"{"data":[{"id":"gpt-4o-mini","type":"openai/chat-completions"},{"id":"flux/schnell","type":"openai/image-generations"},{"id":"claude","type":"anthropic/messages"},{"id":"bare"}]}"#
        let seen = LockIsolated<[URLRequest]>([])
        #expect(try await answer(200, body, seen: seen).models(host: "api.aimlapi.com", key: "sk") == ["gpt-4o-mini"])
        #expect(seen.value.first?.url?.absoluteString == "https://api.aimlapi.com/v1/models")
        #expect(try await answer(200, body, seen: LockIsolated([])).models(host: "api.deepseek.com", key: "sk") == ["bare", "claude", "flux/schnell", "gpt-4o-mini"])
    }

    /// Only the exact AI/ML API host is treated as AI/ML API.
    @Test(arguments: ["api.aimlapi.com.example", "https://example.com/api.aimlapi.com", "aimlapi.com", "https://api.aimlapi.com@example.com"])
    func lookalikesOfAIMLAPIAreOtherServices(host: String) async throws {
        #expect(!OpenAIAddress.isAIMLAPI(OpenAIAddress.base(host)))
        let seen = LockIsolated<[URLRequest]>([])
        try await answer(200, #"{"data":[]}"#, seen: seen).check(host: host, key: "sk")
        #expect(seen.value.first?.url?.path.hasSuffix("/models") == true)
        #expect(seen.value.first?.url?.host?.lowercased() != "api.aimlapi.com")
    }

    @Test(arguments: [("api.trustedrouter.com", "OnlySwitch"), ("api.martllm.com", "OnlySwitch"), ("openrouter.ai", nil), ("api.deepseek.com", nil), ("api.openai.com", nil), ("api.aimlapi.com", nil)])
    func onlyTheRoutersThatShowAppsAreToldTheApp(host: String, title: String?) async throws {
        let seen = LockIsolated<[URLRequest]>([])
        _ = try await answer(200, #"{"data":[]}"#, seen: seen).models(host: host, key: "sk")
        #expect(seen.value.map { $0.value(forHTTPHeaderField: "X-Title") } == [title])
        #expect(OpenAIAddress.headers(host)["X-Title"] == title)
    }

    @Test(arguments: [(401, ModelRequestFailure.missingCredentials), (402, .usageLimitReached), (404, .other)])
    func aRefusalIsExplained(status: Int, expected: ModelRequestFailure) async {
        let server = answer(status, "{}", seen: LockIsolated([]))
        await #expect(throws: expected) { try await server.check(host: "api.deepseek.com", key: "sk") }
    }

    @Test func geminiSaysThatAKeyIsWrongWithStatus400() {
        #expect(ModelRequestFailure.classify(status: 400, body: #"{"error":{"message":"API key not valid. Please pass a valid API key.","details":[{"reason":"API_KEY_INVALID"}]}}"#) == .missingCredentials)
    }
}
