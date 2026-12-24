//
//  CodexService.swift
//  Modules
//
//  Created by Codex on 28.03.26.
//

import CodexKit
import Dependencies
import DependenciesMacros
import Foundation
#if canImport(AppKit)
import AppKit
#endif

public enum CodexError: Error {
    case uninitialized
}

final class CodexLive: Sendable {
    @Sendable
    func signIn() async throws -> ChatGPTSession {
        await prepareForInteractiveSignIn()
        return try await signInOnMainActor()
    }

    @Sendable
    func signOut() async throws {
        try await codexRuntimePool.signOut()
    }

    @Sendable
    func currentSession() async -> ChatGPTSession? {
        await codexRuntimePool.currentSession()
    }

    @Sendable
    func chat(_ model: String, _ prompt: String) async throws -> String {
        let stream = try await codexRuntimePool.chatStream(model: model, prompt: prompt)
        var finalText = ""
        for try await event in stream {
            switch event {
            case let .contentDelta(delta):
                finalText += delta
            case let .completed(text):
                finalText = text
            case .thinkingDelta:
                break
            }
        }
        return finalText
    }
    
    @Sendable
    func chatStream(_ model: String, _ prompt: String) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        try await codexRuntimePool.chatStream(model: model, prompt: prompt)
    }

    func instructedChatStream(_ request: ModelGenerationRequest) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        try await codexRuntimePool.chatStream(
            model: request.model, prompt: request.prompt, purpose: request.purpose,
            instructions: request.systemInstructions, conversationID: request.conversationID, images: request.images,
            effort: request.effort
        )
    }

    func generateApp(_ request: ModelGenerationRequest) async throws -> String {
        let stream = try await codexRuntimePool.chatStream(
            model: request.model, prompt: request.prompt, purpose: request.purpose,
            instructions: request.systemInstructions, conversationID: request.conversationID, images: request.images,
            effort: request.effort
        )
        var result = ""
        for try await event in stream {
            if case let .contentDelta(delta) = event { result += delta }
            if case let .completed(final) = event, !final.isEmpty { result = final }
        }
        return result
    }

    private static let lowEffortModels: Set<String> = [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna",
        "gpt-5.6-luna",
    ]

    /// CodexKit always sends an effort, so medium stands for "as before". Only a transient runtime may differ: a kept one
    /// would hand its effort on to later requests.
    static func reasoningEffort(
        _ effort: ModelGenerationEffort?, model: String, purpose: ModelGenerationPurpose
    ) -> ReasoningEffort {
        guard effort == .low, purpose.usesTransientCodexRuntime, lowEffortModels.contains(model) else { return .medium }
        return .low
    }

    @Sendable
    func test() async -> Bool {
        await currentSession() != nil
    }

    @MainActor
    private func signInOnMainActor() async throws -> ChatGPTSession {
        try await codexRuntimePool.signIn()
    }

    @MainActor
    private func prepareForInteractiveSignIn() {
#if canImport(AppKit)
        NSApp.activate(ignoringOtherApps: true)
#endif
    }
}

private actor CodexRuntimePool {
    private struct RuntimeEntry {
        let runtime: AgentRuntime
        var restored: Bool
        var threadID: String?
        var conversationThreadIDs: [UUID: String]
    }

    private var runtimes: [String: RuntimeEntry] = [:]

    private let defaultModel = "codex-mini-latest"
    private let secureStoreService = "OnlySwitch.Codex.ChatGPTSession"
    private let secureStoreAccount = "main"
    private var sharedAuthProvider: CodexSharedAuthProvider?

    func signIn() async throws -> ChatGPTSession {
        let runtime = try ensureRuntime(for: defaultModel)
        try await ensureRestored(for: defaultModel)
        return try await runtime.signIn()
    }

    func signOut() async throws {
        let modelKeys = Array(runtimes.keys)
        for model in modelKeys {
            guard let entry = runtimes[model] else { continue }
            try await entry.runtime.signOut()
            runtimes[model]?.threadID = nil
            runtimes[model]?.conversationThreadIDs.removeAll()
        }
        if modelKeys.isEmpty {
            let runtime = try ensureRuntime(for: defaultModel)
            try await ensureRestored(for: defaultModel)
            try await runtime.signOut()
        }
    }

    func currentSession() async -> ChatGPTSession? {
        do {
            _ = try ensureRuntime(for: defaultModel)
            try await ensureRestored(for: defaultModel)
            return await runtimes[defaultModel]?.runtime.currentSession()
        } catch {
            return nil
        }
    }

    func chatStream(model: String, prompt: String, purpose: ModelGenerationPurpose = .chat, instructions: String = AppleScriptSystemPrompt.withCurrentMacOSVersion, conversationID: UUID? = nil, images: [ModelGenerationImage] = [], effort: ModelGenerationEffort? = nil) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        if purpose.usesTransientCodexRuntime {
            return try await transientStream(
                model: model, prompt: prompt, instructions: instructions, images: images,
                effort: CodexLive.reasoningEffort(effort, model: model, purpose: purpose)
            )
        }
        let key = purpose == .chat ? model : "\(purpose.rawValue)::\(model)"
        let runtime = try ensureRuntime(for: key, model: model, instructions: instructions)
        try await ensureRestored(for: key)
        guard let session = await runtime.currentSession(), !session.accessToken.isEmpty else {
            throw CodexError.uninitialized
        }

        let threadID: String
        if let conversationID, let existingThreadID = runtimes[key]?.conversationThreadIDs[conversationID] {
            threadID = existingThreadID
        } else if conversationID == nil, let existingThreadID = runtimes[key]?.threadID {
            threadID = existingThreadID
        } else {
            let thread = try await runtime.createThread(title: purpose == .aphrodite ? "Aphrodite" : "OnlyAgent")
            threadID = thread.id
            if let conversationID { runtimes[key]?.conversationThreadIDs[conversationID] = threadID }
            else { runtimes[key]?.threadID = threadID }
        }

        let userPrompt = UserMessageRequest(text: prompt, images: Self.attachments(for: images))
        return Self.forward(try await runtime.streamMessage(userPrompt, in: threadID))
    }

    /// One runtime per request, held only in memory. CodexKit's GRDB store writes message images to disk.
    private func transientStream(
        model: String, prompt: String, instructions: String, images: [ModelGenerationImage], effort: ReasoningEffort
    ) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        let runtime = try makeRuntime(
            model: model, instructions: instructions, stateStore: InMemoryRuntimeStateStore(), effort: effort
        )
        _ = try await runtime.restore()
        guard let session = await runtime.currentSession(), !session.accessToken.isEmpty else {
            throw CodexError.uninitialized
        }
        let thread = try await runtime.createThread(title: "OnlyAgent")
        let message = UserMessageRequest(text: prompt, images: Self.attachments(for: images))
        return Self.forward(try await runtime.streamMessage(message, in: thread.id))
    }

    private static func attachments(for images: [ModelGenerationImage]) -> [AgentImageAttachment] {
        images.map { AgentImageAttachment(mimeType: $0.mimeType, data: $0.data) }
    }

    private static func forward(
        _ eventStream: AsyncThrowingStream<AgentEvent, Error>
    ) -> AsyncThrowingStream<ModelStreamEvent, Error> {
        return AsyncThrowingStream { continuation in
            let worker = Task {
                var finalText = ""
                
                do {
                    for try await event in eventStream {
                        switch event {
                        case let .assistantMessageDelta(_, _, delta):
                            finalText += delta
                            continuation.yield(.contentDelta(delta))
                        case let .messageCommitted(message):
                            if message.role == .assistant && finalText.isEmpty {
                                finalText = message.text
                            }
                        default:
                            break
                        }
                    }
                    continuation.yield(.completed(finalText: finalText))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in worker.cancel() }
        }
    }

    private func ensureRuntime(for key: String, model: String? = nil, instructions: String = AppleScriptSystemPrompt.withCurrentMacOSVersion) throws -> AgentRuntime {
        if let entry = runtimes[key] {
            return entry.runtime
        }

        let runtime = try makeRuntime(
            model: model ?? key,
            instructions: instructions,
            stateStore: try GRDBRuntimeStateStore(url: runtimeStateURL(for: key))
        )
        runtimes[key] = .init(runtime: runtime, restored: false, threadID: nil, conversationThreadIDs: [:])
        return runtime
    }

    private func makeRuntime(
        model: String, instructions: String, stateStore: any RuntimeStateStoring, effort: ReasoningEffort = .medium
    ) throws -> AgentRuntime {
        let secureStore = KeychainSessionSecureStore(service: secureStoreService, account: secureStoreAccount)
        let authProvider = try sharedAuthProvider
            ?? CodexSharedAuthProvider(base: ChatGPTAuthProvider(method: .oauth), store: secureStore)
        sharedAuthProvider = authProvider
        return try AgentRuntime(configuration: .init(
            authProvider: authProvider,
            secureStore: secureStore,
            backend: CodexResponsesBackend(configuration: .init(
                model: model, reasoningEffort: effort, instructions: instructions, enableWebSearch: false
            )),
            approvalPresenter: AutoApprovePresenter(),
            stateStore: stateStore
        ))
    }

    private func ensureRestored(for model: String) async throws {
        guard let entry = runtimes[model] else { return }
        guard !entry.restored else { return }
        _ = try await entry.runtime.restore()
        runtimes[model]?.restored = true
    }

    private func runtimeStateURL(for model: String) -> URL {
        let bundleID = Bundle.main.bundleIdentifier ?? "jacklandrin.OnlySwitch"
        let sanitizedModel = model.replacingOccurrences(
            of: "[^a-zA-Z0-9\\-_.]",
            with: "_",
            options: .regularExpression
        )
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base
            .appending(path: bundleID)
            .appending(path: "CodexRuntime")
            .appending(path: "\(sanitizedModel).sqlite")
    }
}

private struct AutoApprovePresenter: ApprovalPresenting {
    func requestApproval(_ request: ApprovalRequest) async throws -> ApprovalDecision {
        _ = request
        return .approved
    }
}

private let codexRuntimePool = CodexRuntimePool()
