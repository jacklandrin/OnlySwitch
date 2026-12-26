//
//  ModelProviderService.swift
//  Modules
//
//  Created by Bo Liu on 13.12.25.
//

import Dependencies
import DependenciesMacros
import CodexKit
import Foundation
import Networking

public enum ModelGenerationPurpose: String, Codable, Sendable {
    case chat, aphrodite, agent, screenGuide

    /// Screen Guide sends screenshots, which must never reach CodexKit's on-disk thread store.
    var usesTransientCodexRuntime: Bool { self == .screenGuide }

    /// Ollama rejects `think` for models that cannot, and vision models often lack it. A Screen Guide request can go
    /// without a picture to any of them.
    func ollamaThink(hasImages: Bool) -> Bool? { hasImages || self == .screenGuide ? nil : true }
}

/// Only Claude, OpenAI and Codex models that are known to accept it get one; see each client. Gemini and Ollama never do.
public enum ModelGenerationEffort: String, Equatable, Sendable { case low }

public struct ModelGenerationImage: Equatable, Sendable {
    public var data: Data
    public var mimeType: String

    public init(data: Data, mimeType: String) {
        self.data = data
        self.mimeType = mimeType
    }
}

public enum ModelProviderServiceError: Error, Sendable {
    case unsupportedPlatform
}

public struct ModelGenerationRequest: Equatable, Sendable {
    public var provider: ModelProvider
    public var model: String
    public var purpose: ModelGenerationPurpose
    public var systemInstructions: String
    public var prompt: String
    public var maximumOutputTokens: Int
    public var conversationID: UUID?
    public var images: [ModelGenerationImage]
    /// Nil sends what has always been sent.
    public var effort: ModelGenerationEffort?

    public init(provider: ModelProvider, model: String, purpose: ModelGenerationPurpose, systemInstructions: String, prompt: String, maximumOutputTokens: Int, conversationID: UUID? = nil, images: [ModelGenerationImage] = [], effort: ModelGenerationEffort? = nil) {
        self.provider = provider; self.model = model; self.purpose = purpose
        self.systemInstructions = systemInstructions; self.prompt = prompt; self.maximumOutputTokens = maximumOutputTokens
        self.conversationID = conversationID
        self.images = images
        self.effort = effort
    }
}

@DependencyClient
public struct ModelProviderService: Sendable {
    public var setAPIKey: @Sendable (ModelProvider, String, String) -> Void
    public var models: @Sendable (ModelProvider) async throws -> [ProviderModel] = { _ in [] }
    public var chatStream: @Sendable (
        ModelProvider,
        _ model: String,
        _ prompt: String
    ) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> = { _, _, _ in
        AsyncThrowingStream { continuation in
            continuation.yield(.completed(finalText: ""))
            continuation.finish()
        }
    }
    public var chat: @Sendable (ModelProvider, _ model: String, _ prompt: String) async throws -> String = { _,_,_ in "" }
    public var generateApp: @Sendable (ModelGenerationRequest) async throws -> String = { _ in "" }
    /// Streams a reply using the request's own system instructions instead of
    /// the AppleScript-only default used by `chatStream`.
    public var instructedChatStream: @Sendable (ModelGenerationRequest) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> = { _ in
        AsyncThrowingStream { continuation in
            continuation.yield(.completed(finalText: ""))
            continuation.finish()
        }
    }
    /// Why the provider cannot be used, or nil when it can.
    public var test: @Sendable (ModelProvider) async -> ModelRequestFailure? = { _ in nil }
    public var codexSignIn: @Sendable () async throws -> ChatGPTSession = {
        throw CodexError.uninitialized
    }
    public var codexSignOut: @Sendable () async throws -> Void = {}
    public var codexCurrentSession: @Sendable () async -> ChatGPTSession? = { nil }
}

extension ModelProviderService: DependencyKey {
    static public var liveValue: Self {
        if #available(macOS 26.0, *) {
        let ollamaClient = OllamaLive()
        let openAIClient = OpenAILive()
        let codexClient = CodexLive()
        let geminiClient = GeminiLive()
        let claudeClient = ClaudeLive()
        let providerModelsRemoteService = ProviderModelsRemoteService()
        
        return .init { provider, apiKey, host in
            switch provider {
                case .ollama:
                    ollamaClient.setHost(host: host)
                case .openai:
                    openAIClient.setAPIToken(apiKey, host: host)
                case .codex:
                    break
                case .gemini:
                    geminiClient.setAPIKey(apiKey)
                case .claude:
                    claudeClient.setAPIKey(apiKey)
            }
        } models: { provider in
            switch provider {
                case .ollama:
                    return try await ollamaClient.models()
                case .openai:
                    // A service without a list may still know OpenAI's names.
                    if let own = try await openAIClient.ownModels(), !own.isEmpty { return own.map(ProviderModel.init(model:)) }
                    return try await providerModelsRemoteService.models(for: .openai).map(ProviderModel.init(model:))
                case .codex:
                    return try await providerModelsRemoteService.models(for: .codex).map(ProviderModel.init(model:))
                case .gemini:
                    return try await providerModelsRemoteService.models(for: .gemini).map(ProviderModel.init(model:))
                case .claude:
                    return try await providerModelsRemoteService.models(for: .claude).map(ProviderModel.init(model:))
            }
        } chatStream: { provider, model, prompt in
            switch provider {
                case .ollama:
                    return try await ollamaClient.chatStream(model, prompt)
                case .openai:
                    return try await openAIClient.chatStream(model, prompt)
                case .codex:
                    return try await codexClient.chatStream(model, prompt)
                case .gemini:
                    return try await geminiClient.chatStream(model, prompt)
                case .claude:
                    return try await claudeClient.chatStream(model, prompt)
            }
        } chat: { provider, model, prompt in
            let stream: AsyncThrowingStream<ModelStreamEvent, Error>
            switch provider {
                case .ollama:
                    stream = try await ollamaClient.chatStream(model, prompt)
                case .openai:
                    stream = try await openAIClient.chatStream(model, prompt)
                case .codex:
                    stream = try await codexClient.chatStream(model, prompt)
                case .gemini:
                    stream = try await geminiClient.chatStream(model, prompt)
                case .claude:
                    stream = try await claudeClient.chatStream(model, prompt)
            }
            
            var accumulatedContent = ""
            for try await event in stream {
                switch event {
                case let .contentDelta(delta):
                    accumulatedContent += delta
                case let .completed(finalText):
                    return finalText.isEmpty ? accumulatedContent : finalText
                case .thinkingDelta:
                    break
                }
            }
            return accumulatedContent
        } generateApp: { request in
            if request.provider == .codex {
                return try await codexClient.generateApp(request)
            }
            let stream: AsyncThrowingStream<ModelStreamEvent, Error>
            switch request.provider {
            case .ollama: stream = try await ollamaClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, images: request.images, purpose: request.purpose)
            case .openai: stream = try await openAIClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images, effort: request.effort)
            case .gemini: stream = try await geminiClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images)
            case .claude: stream = try await claudeClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images, effort: request.effort)
            case .codex: fatalError("handled above")
            }
            var result = ""
            for try await event in stream {
                if case let .contentDelta(delta) = event { result += delta }
                if case let .completed(final) = event, !final.isEmpty { result = final }
            }
            return result
        } instructedChatStream: { request in
            switch request.provider {
            case .ollama: return try await ollamaClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, images: request.images, purpose: request.purpose)
            case .openai: return try await openAIClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images, effort: request.effort)
            case .codex: return try await codexClient.instructedChatStream(request)
            case .gemini: return try await geminiClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images)
            case .claude: return try await claudeClient.chatStream(request.model, request.prompt, systemInstructions: request.systemInstructions, maximumOutputTokens: request.maximumOutputTokens, images: request.images, effort: request.effort)
            }
        } test: { provider in
            switch provider {
                case .ollama:
                    return nil
                case .openai:
                    return await openAIClient.test()
                case .codex:
                    return await codexClient.test() ? nil : .missingCredentials
                case .gemini:
                    return await geminiClient.test()
                case .claude:
                    return await claudeClient.test()
            }
        } codexSignIn: {
            try await codexClient.signIn()
        } codexSignOut: {
            try await codexClient.signOut()
        } codexCurrentSession: {
            await codexClient.currentSession()
        }
        } else {
            return .unsupportedPlatformValue
        }
    }

    private static let unsupportedPlatformValue = Self(
        setAPIKey: { _, _, _ in },
        models: { _ in throw ModelProviderServiceError.unsupportedPlatform },
        chatStream: { _, _, _ in throw ModelProviderServiceError.unsupportedPlatform },
        chat: { _, _, _ in throw ModelProviderServiceError.unsupportedPlatform },
        generateApp: { _ in throw ModelProviderServiceError.unsupportedPlatform },
        instructedChatStream: { _ in throw ModelProviderServiceError.unsupportedPlatform },
        test: { _ in .other },
        codexSignIn: { throw ModelProviderServiceError.unsupportedPlatform },
        codexSignOut: { throw ModelProviderServiceError.unsupportedPlatform },
        codexCurrentSession: { nil }
    )
    
    static public var testValue: Self { Self() }
}

extension DependencyValues {
    public var modelProviderService: ModelProviderService {
        get { self[ModelProviderService.self] }
        set { self[ModelProviderService.self] = newValue }
    }
}
