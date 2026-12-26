import AppKit
import ComposableArchitecture
import Extensions
import Foundation
import OnlyAgent
import ScreenGuide
import Testing
@testable import AppFeature

struct ScreenGuideLiveTests {
    private func window(_ id: Int, pid: Int, layer: Int = 0, width: Int = 400, alpha: Double = 1) -> [String: Any] {
        [
            kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
            kCGWindowAlpha as String: alpha,
            kCGWindowBounds as String: ["X": -900, "Y": 40, "Width": width, "Height": 300],
        ]
    }

    @Test func picksTheFrontmostNormalWindowOfTheApp() {
        let list = [
            window(1, pid: 9), window(2, pid: 5, layer: 25), window(3, pid: 5, width: 10),
            window(4, pid: 5, alpha: 0), window(5, pid: 5), window(6, pid: 5),
        ]
        let found = ScreenGuideWindows.frontWindow(pid: 5, in: list)
        #expect(found?.id == 5)
        #expect(found?.frame == CGRect(x: -900, y: 40, width: 400, height: 300))
        #expect(ScreenGuideWindows.frontWindow(pid: 77, in: list) == nil)
    }

    @Test func aWindowBehindAnotherAppHasNoFrame() {
        let list = [window(1, pid: 9), window(5, pid: 5)]
        let frame = CGRect(x: -900, y: 40, width: 400, height: 300)
        func found(_ id: CGWindowID, frontmost: pid_t?) -> CGRect? {
            ScreenGuideWindows.frontFrame(of: id, frontmost: frontmost, own: 1, in: list)
        }
        #expect(found(5, frontmost: 5) == frame)
        #expect(found(5, frontmost: 1) == frame)
        #expect(found(5, frontmost: 9) == nil)
        #expect(found(6, frontmost: 5) == nil)
    }

    @MainActor @Test func escapeClosesThePanelWithoutATextField() throws {
        let panel = ScreenGuidePanel()
        var cancels = 0
        panel.onCancel = { cancels += 1 }
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        ))
        panel.sendEvent(escape)
        #expect(cancels == 1)
    }

    private let request = ScreenGuideModelRequest(systemInstructions: "S", prompt: "P", jpeg: Data([1, 2]))
    private let model = CurrentAIModel(provider: "claude", model: "test-model")

    @Test func sendsOneImageRequestToTheSelectedModel() async throws {
        var service = ModelProviderService()
        service.instructedChatStream = { sent in
            #expect(sent.provider == .claude && sent.model == "test-model" && sent.purpose == .screenGuide)
            #expect(sent.images == [ModelGenerationImage(data: Data([1, 2]), mimeType: "image/jpeg")])
            return AsyncThrowingStream { continuation in
                continuation.yield(.contentDelta("Hel"))
                continuation.yield(.contentDelta("lo"))
                continuation.yield(.completed(finalText: ""))
                continuation.finish()
            }
        }
        #expect(try await ScreenGuideModelClient.ask(request, model: model, service: service) == "Hello")
    }

    /// An operating step whose controls say enough. Nothing may stand in for the picture.
    @Test func sendsNoImageWithoutAPicture() async throws {
        let sent = LockIsolated<[ModelGenerationRequest]>([])
        var service = ModelProviderService()
        service.instructedChatStream = { request in
            sent.withValue { $0.append(request) }
            return AsyncThrowingStream { continuation in
                continuation.yield(.contentDelta("Hello"))
                continuation.finish()
            }
        }
        let request = ScreenGuideModelRequest(systemInstructions: "S", prompt: "P", jpeg: nil)
        #expect(try await ScreenGuideModelClient.ask(request, model: model, service: service) == "Hello")
        #expect(sent.value.count == 1 && sent.value.first?.images.isEmpty == true)
        #expect(sent.value.first?.purpose == .screenGuide && sent.value.first?.prompt == "P")
    }

    @Test func passesTheReplyOnAsItArrives() async throws {
        var service = ModelProviderService()
        service.instructedChatStream = { _ in
            AsyncThrowingStream { continuation in
                for event in [ModelStreamEvent.thinkingDelta("secret"), .contentDelta("Hel"), .contentDelta("lo"), .completed(finalText: "Hello")] {
                    continuation.yield(event)
                }
                continuation.finish(throwing: URLError(.timedOut))
            }
        }
        var events: [ScreenGuideModelEvent] = []
        await #expect(throws: ScreenGuideFailure.timedOut) {
            for try await event in ScreenGuideModelClient.stream(request, model: model, service: service) { events.append(event) }
        }
        #expect(events == [.working, .text("Hel"), .text("lo"), .completed("Hello")])
    }

    @Test func endingTheStreamCancelsTheRequest() async throws {
        let cancelled = AsyncStream.makeStream(of: Void.self)
        var service = ModelProviderService()
        service.instructedChatStream = { _ in
            AsyncThrowingStream { continuation in
                continuation.yield(.contentDelta("Hel"))
                continuation.onTermination = { _ in cancelled.continuation.finish() }
            }
        }
        let task = Task { try await ScreenGuideModelClient.ask(request, model: model, service: service) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        for await _ in cancelled.stream {}
    }

    @Test(arguments: [
        (ModelRequestFailure.missingCredentials, ScreenGuideFailure.missingCredentials),
        (.imageUnsupported, .visionUnsupported), (.timedOut, .timedOut), (.other, .requestFailed),
        (.rateLimited, .rateLimited), (.usageLimitReached, .usageLimitReached),
    ])
    func mapsFailures(failure: ModelRequestFailure, expected: ScreenGuideFailure) async {
        var service = ModelProviderService()
        service.instructedChatStream = { _ in throw failure }
        await #expect(throws: expected) {
            try await ScreenGuideModelClient.ask(request, model: model, service: service)
        }
    }

    @Test func listsProvidersInOrderAndSkipsEmptyOnes() {
        let groups = ScreenGuideModelClient.groups([.claude: ["c"], .openai: [], .ollama: ["b", "a"]])
        #expect(groups == [
            ScreenGuideModelGroup(id: "ollama", title: "Ollama", models: ["b", "a"]),
            ScreenGuideModelGroup(id: "claude", title: "Claude", models: ["c"]),
        ])
    }

    @Test func needsASelectedModel() async {
        await #expect(throws: ScreenGuideFailure.noModel) {
            try await ScreenGuideModelClient.ask(request, model: nil, service: ModelProviderService())
        }
    }

    @Test func consentIsPerDestinationAndNotBackedUp() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        #expect(client.scope() == .window)
        client.setScope(.display)
        client.recordConsent("openai|a")
        #expect(client.scope() == .display)
        #expect(client.hasConsent("openai|a") && !client.hasConsent("openai|b"))
        client.resetConsent()
        #expect(!client.hasConsent("openai|a"))
        #expect(UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideScope))
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideConsent))
    }

    @Test func consentToTheOlderTextDoesNotCount() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["claude", "v2|claude", "v3|claude"], forKey: UserDefaults.Key.screenGuideConsent)
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        #expect(!client.hasConsent("claude"))
        client.recordConsent("claude")
        #expect(client.hasConsent("claude"))
    }

    @Test func voiceAndSwitchPreferences() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        #expect(!client.speaksReplies() && client.allowsSwitchControl() && client.speechLocale() == nil)
        client.setSpeaksReplies(true)
        client.setAllowsSwitchControl(false)
        client.setSpeechLocale("de-DE")
        #expect(client.speaksReplies() && !client.allowsSwitchControl() && client.speechLocale() == "de-DE")
        #expect(client.allowsAppControl())
        client.setAllowsAppControl(false)
        #expect(!client.allowsAppControl())
        #expect(UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideAppControl))
        client.setSpeechLocale(nil)
        #expect(client.speechLocale() == nil)
        #expect(!client.allowsAct())
        client.setAllowsAct(true)
        #expect(client.allowsAct())
        // A backup must not turn it on without the explanation.
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideAct))
        #expect(!client.actsWithoutConfirming())
        client.setActsWithoutConfirming(true)
        #expect(client.actsWithoutConfirming())
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideActWithoutConfirming))
    }

    @Test func openListeningIsOffAndNotBackedUp() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        #expect(!client.allowsOpenListening())
        client.setAllowsOpenListening(true)
        #expect(client.allowsOpenListening())
        client.setAllowsOpenListening(false)
        #expect(!client.allowsOpenListening())
        // A backup must not turn it on without the explanation.
        #expect(!UserDefaults.Key.exportableKeys.contains(UserDefaults.Key.screenGuideOpenListening))
    }

    // MARK: Where a request may go

    private static let codex = ScreenGuideModelChoice(provider: "codex", model: "m")
    private static let ollama = ScreenGuideModelChoice(provider: "ollama", model: "vision")

    /// The host may have changed after the consent was checked.
    @Test(arguments: [
        (nil, "claude|elsewhere"), (nil, "codex"), (codex, "claude"), (ollama, "ollama|elsewhere.invalid"),
    ] as [(ScreenGuideModelChoice?, String)])
    func aRequestForAnotherPlaceIsNotSent(choice: ScreenGuideModelChoice?, destinationID: String) async {
        let calls = LockIsolated(0)
        var service = ModelProviderService()
        service.instructedChatStream = { _ in
            calls.withValue { $0 += 1 }
            return AsyncThrowingStream { $0.finish() }
        }
        var request = request
        request.model = choice
        request.destinationID = destinationID
        await #expect(throws: ScreenGuideFailure.requestFailed) {
            try await ScreenGuideModelClient.ask(request, model: model, service: service)
        }
        #expect(calls.value == 0)
    }

    @Test(arguments: [nil, codex, ollama] as [ScreenGuideModelChoice?])
    func aRequestForTheRightPlaceIsSent(choice: ScreenGuideModelChoice?) async throws {
        var request = request
        request.model = choice
        let target = choice ?? ScreenGuideModelChoice(provider: "claude", model: "test-model")
        request.destinationID = try #require(ScreenGuideModelClient.app.destinationOf(target)).id
        let sent = try await sent(request)
        #expect(sent.count == 1 && sent.first?.provider.rawValue == target.provider && sent.first?.model == target.model)
    }

    /// Hosts and consents are settings.
    @Test(.timeLimit(.minutes(1))) func aChangedSettingIsReported() async {
        let changes = ScreenGuideModelClient.app.changes()
        let isReported = LockIsolated(false)
        let listening = Task { for await _ in changes { isReported.setValue(true); break } }
        let deadline = ContinuousClock.now + .seconds(3)
        // More than once, because listening may begin a moment later.
        while !isReported.value, ContinuousClock.now < deadline {
            NotificationCenter.default.post(name: UserDefaults.didChangeNotification, object: UserDefaults.standard)
            try? await Task.sleep(for: .milliseconds(5))
        }
        listening.cancel()
        #expect(isReported.value)
    }

    /// Not a setting in `UserDefaults`, so it needs a watcher of its own.
    @Test(.timeLimit(.minutes(1))) func anotherSelectedModelIsReported() async {
        await withDependencies { $0.defaultFileStorage = .inMemory } operation: {
            let reports = LockIsolated(0)
            @Shared(.currentAIModel) var current
            let changes = ScreenGuideSettingsChanges.stream()
            let listening = Task { for await _ in changes { reports.withValue { $0 += 1 } } }
            for number in 1...3 {
                // Other tests change settings meanwhile, so this only tells that the model is not missed.
                let before = reports.value
                $current.withLock { $0 = CurrentAIModel(provider: "ollama", model: "m\(number)") }
                let deadline = ContinuousClock.now + .seconds(3)
                while reports.value == before, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
                #expect(reports.value > before)
            }
            listening.cancel()
        }
    }

    // MARK: The model for operating apps

    private func sent(_ request: ScreenGuideModelRequest) async throws -> [ModelGenerationRequest] {
        let sent = LockIsolated<[ModelGenerationRequest]>([])
        var service = ModelProviderService()
        service.instructedChatStream = { request in
            sent.withValue { $0.append(request) }
            return AsyncThrowingStream { $0.finish() }
        }
        _ = try await ScreenGuideModelClient.ask(request, model: model, service: service)
        return sent.value
    }

    @Test func aRequestWithItsOwnModelGoesThere() async throws {
        var request = request
        request.model = ScreenGuideModelChoice(provider: "openai", model: "gpt-6-luna")
        request.effort = .low
        let sent = try await sent(request)
        #expect(sent.count == 1 && sent.first?.provider == .openai && sent.first?.model == "gpt-6-luna")
        #expect(sent.first?.effort == .low && sent.first?.purpose == .screenGuide)
    }

    @Test func otherRequestsUseTheSelectedModelAndNoEffort() async throws {
        let sent = try await sent(request)
        #expect(sent.count == 1 && sent.first?.provider == .claude && sent.first?.model == "test-model")
        #expect(sent.first?.effort == nil)
    }

    /// Drawings are long. A model that may allow less keeps the usual limit instead of refusing.
    @Test(arguments: [("claude", "claude-haiku-5-5", 16384), ("claude", "claude-unknown", 4096)])
    func aRequestMayAskForALongerReply(provider: String, model: String, expected: Int) async throws {
        var request = request
        #expect(try await sent(request).first?.maximumOutputTokens == 4096)
        request.model = ScreenGuideModelChoice(provider: provider, model: model)
        request.maximumOutputTokens = 16384
        #expect(try await sent(request).first?.maximumOutputTokens == expected)
    }

    /// Falling back to the selected model would send to a place whose consent was not checked.
    @Test func anUnknownProviderIsNeverReplaced() async {
        var request = request
        request.model = ScreenGuideModelChoice(provider: "gone", model: "m")
        await #expect(throws: ScreenGuideFailure.noModel) { try await sent(request) }
        #expect(ScreenGuideModelClient.app.destinationOf(.init(provider: "gone", model: "m")) == nil)
    }

    @Test func aChosenModelHasTheDestinationOfItsProvider() {
        let client = ScreenGuideModelClient.app
        #expect(client.destinationOf(.init(provider: "claude", model: "m")) == .init(id: "claude", displayName: "Claude"))
        #expect(client.destinationOf(.init(provider: "codex", model: "m")) == .init(id: "codex", displayName: "Codex (OpenAI)"))
        // The host is part of it.
        #expect(client.destinationOf(.init(provider: "openai", model: "m"))?.id.hasPrefix("openai|") == true)
    }

    @Test func theModelForOperatingAppsIsStoredAndCleared() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ScreenGuidePreferencesClient.userDefaults(defaults).actModel() == nil)
        // Ollama's names have colons and slashes.
        for choice in [
            ScreenGuideModelChoice(provider: "ollama", model: "hf.co/a|b/c:7b-q4"), .init(provider: "claude", model: "claude-haiku-5-5"),
        ] {
            ScreenGuidePreferencesClient.userDefaults(defaults).setActModel(choice)
            #expect(ScreenGuidePreferencesClient.userDefaults(defaults).actModel() == choice)
        }
        ScreenGuidePreferencesClient.userDefaults(defaults).setActModel(nil)
        #expect(ScreenGuidePreferencesClient.userDefaults(defaults).actModel() == nil)
        #expect(defaults.object(forKey: UserDefaults.Key.screenGuideActModel) == nil)
    }

    /// What cannot be read means the same model as for questions, as if nothing had been chosen.
    @Test func aStoredModelThatMakesNoSenseIsIgnored() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        let garbage: [Any] = [
            "", "claude", "{", 7, true, Data([0xFF, 0x00]), [String](), ["claude"], [String: String](), ["provider": "claude"],
            ["model": "m"], ["provider": 1, "model": 2],
        ]
        for value in garbage {
            defaults.set(value, forKey: UserDefaults.Key.screenGuideActModel)
            #expect(client.actModel() == nil, "\(value)")
        }
        for choice in [ScreenGuideModelChoice(provider: "gone", model: "m"), .init(provider: "claude", model: "")] {
            client.setActModel(choice)
            #expect(client.actModel() == nil, "\(choice)")
        }
    }

    /// Like the model for questions. Consent is not in a backup, so an imported choice still asks before anything is sent.
    @Test func theModelForOperatingAppsIsBackedUpWithoutConsent() throws {
        let suite = "ScreenGuideLiveTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let choice = ScreenGuideModelChoice(provider: "openai", model: "gpt-6-luna")
        ScreenGuidePreferencesClient.userDefaults(defaults).setActModel(choice)
        ScreenGuidePreferencesClient.userDefaults(defaults).recordConsent("openai|api.openai.com")
        let exported = SettingsBackup(
            preferences: SettingsBackup.collectPreferences(from: defaults), sharedPreferences: [:], radioStations: [],
            evolution: EvolutionBackup(preExecution: nil, commands: [])
        )
        let imported = try SettingsBackup(data: try exported.encoded())
        defaults.removePersistentDomain(forName: suite)
        SettingsBackup.replace(imported.preferences, in: defaults, isAllowed: SettingsBackup.isExportablePreference)
        let client = ScreenGuidePreferencesClient.userDefaults(defaults)
        #expect(client.actModel() == choice && !client.hasConsent("openai|api.openai.com"))
    }
}
