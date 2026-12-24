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
}
