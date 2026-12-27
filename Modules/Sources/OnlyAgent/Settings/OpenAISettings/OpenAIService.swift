//
//  OpenAIService.swift
//  Modules
//
//  Created by Bo Liu on 20.11.25.
//

import Dependencies
import DependenciesMacros
import AIProxy
import Foundation
import Sharing

public enum OpenAIError: Error {
    case uninitialized
}

final class OpenAILive: Sendable {
    @Sendable
    func setAPIToken(_ apiToken: String, host: String = "api.openai.com") {
        @Shared(.openAIAPIKey) var apiKeyShared: String = ""
        @Shared(.openAIHost) var hostShared
        guard !apiToken.isEmpty else {
            return
        }
        $apiKeyShared.withLock { $0 = apiToken }
        $hostShared.withLock { $0 = host }
    }
    
    @Sendable
    func chat(_ model: String, _ prompt: String) async throws -> String {
        let stream = try await chatStream(model, prompt)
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
    func chatStream(_ model: String, _ prompt: String, systemInstructions: String = AppleScriptSystemPrompt.withCurrentMacOSVersion, maximumOutputTokens: Int? = nil, images: [ModelGenerationImage] = [], effort: ModelGenerationEffort? = nil) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        @Shared(.openAIAPIKey) var apiKeyShared: String = ""
        @Shared(.openAIHost) var hostShared
        let apiKey: String = apiKeyShared
        let host: String = hostShared
        
        guard !apiKey.isEmpty else {
            throw OpenAIError.uninitialized
        }
        
        let openAIService = AIProxy.openAIDirectService(
            unprotectedAPIKey: apiKey,
            // Names its version itself.
            baseURL: OpenAIAddress.base(host),
            requestFormat: .noVersionPrefix
        )
        let stream = try await openAIService.streamingChatCompletionRequest(
            body: try Self.requestBody(
                model: model, prompt: prompt, systemInstructions: systemInstructions,
                maximumOutputTokens: maximumOutputTokens, images: images, effort: effort, host: host
            ),
            secondsToWait: 120,
            additionalHeaders: OpenAIAddress.headers(host)
        )
        
        return AsyncThrowingStream { continuation in
            let worker = Task {
                var finalText = ""
                
                do {
                    for try await chunk in stream {
                        for choice in chunk.choices {
                            guard let delta = choice.delta.content, !delta.isEmpty else { continue }
                            finalText += delta
                            continuation.yield(.contentDelta(delta))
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
    
    static func requestBody(
        model: String, prompt: String, systemInstructions: String, maximumOutputTokens: Int?,
        images: [ModelGenerationImage], effort: ModelGenerationEffort?, host: String
    ) throws -> OpenAIChatCompletionRequestBody {
        .init(
            model: model,
            messages: [
                .system(content: .text(systemInstructions)),
                try userMessage(prompt: prompt, images: images)
            ],
            maxCompletionTokens: maximumOutputTokens,
            reasoningEffort: reasoningEffort(effort, model: model, host: host)
        )
    }

    /// The models documented to reason with medium effort unless told otherwise.
    /// https://developers.openai.com/api/docs/models
    private static let effortModels: Set<String> = [
        "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6.1-sol", "gpt-6-astra", "gpt-6-sol", "gpt-6-luna",
        "gpt-5.6", "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna", "gpt-5.5",
    ]

    /// Only for OpenAI itself: a compatible server may know a model by this name and still refuse the parameter.
    static func reasoningEffort(
        _ effort: ModelGenerationEffort?, model: String, host: String
    ) -> OpenAIChatCompletionRequestBody.ReasoningEffort? {
        guard let effort, isOfficial(host: host), effortModels.contains(model) else { return nil }
        return switch effort {
        case .low: .low
        }
    }

    static func isOfficial(host: String) -> Bool {
        let address = host.isEmpty ? "api.openai.com" : host
        return URL(string: address.contains("://") ? address : "https://\(address)")?.host?.lowercased() == "api.openai.com"
    }

    static func userMessage(
        prompt: String, images: [ModelGenerationImage]
    ) throws -> OpenAIChatCompletionRequestBody.Message {
        guard !images.isEmpty else { return .user(content: .text(prompt)) }
        let parts = try images.map { image -> OpenAIChatCompletionRequestBody.Message.ContentPart in
            guard let url = URL(string: "data:\(image.mimeType);base64,\(image.data.base64EncodedString())") else {
                throw ModelRequestFailure.other
            }
            return .imageURL(url)
        }
        return .user(content: .parts([.text(prompt)] + parts))
    }

    /// What the service at another address offers, or nil for OpenAI itself, whose models are in the catalog.
    func ownModels() async throws -> [String]? {
        @Shared(.openAIAPIKey) var apiKey: String = ""
        @Shared(.openAIHost) var host
        guard !Self.isOfficial(host: host) else { return nil }
        guard !apiKey.isEmpty else { throw OpenAIError.uninitialized }
        return try await OpenAICompatibleServer.live.models(host: host, key: apiKey)
    }

    @Sendable
    func test() async -> ModelRequestFailure? {
        do {
            @Shared(.openAIAPIKey) var apiKey: String = ""
            @Shared(.openAIHost) var host
            if !Self.isOfficial(host: host) {
                guard !apiKey.isEmpty else { throw OpenAIError.uninitialized }
                try await OpenAICompatibleServer.live.check(host: host, key: apiKey)
                return nil
            }
            _ = try await chat("gpt-6-luna", "Hello")
            return nil
        } catch {
            return ModelRequestFailure(error)
        }
    }
}
