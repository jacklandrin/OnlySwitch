//
//  OllamaRequestService.swift
//  Modules
//
//  Created by Bo Liu on 18.11.25.
//

import Dependencies
import Alamofire
import Sharing
import Foundation
import Ollama

@available(macOS 26.0, *)
final class OllamaLive: Sendable {
    private let client = LockIsolated<(host: URL, client: Client)?>(nil)
    
    /// People leave out the scheme, or paste the address of the API below the host.
    static func url(_ host: String) -> URL {
        var address = host.pasted
        if !address.contains("://") { address = "http://\(address)" }
        for ending in ["/", "/api", "/v1", "/"] where address.hasSuffix(ending) { address.removeLast(ending.count) }
        guard let url = URL(string: address), url.host != nil else { return URL(string: "http://localhost:11434")! }
        return url
    }

    @MainActor
    private func getOrCreateClient() -> Client {
        @Shared(.ollamaUrl) var ollamaUrl: String
        let url = Self.url(ollamaUrl)
        // An imported settings backup changes the host without `setHost`.
        if let existing = client.value, existing.host == url {
            return existing.client
        }
        let newClient = Client(host: url)
        client.setValue((url, newClient))
        return newClient
    }
    
    @Sendable
    func setHost(host: String) {
        @Shared(.ollamaUrl) var ollamaUrl: String
        $ollamaUrl.withLock { $0 = host }
        Task { @MainActor in
            let url = Self.url(host)
            let newClient = Client(host: url)
            client.setValue((url, newClient))
        }
    }
    
    func models() async throws -> [ProviderModel] {
        @Shared(.ollamaUrl) var ollamaUrl: String
        // The list comes at once or not at all, unlike a reply.
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 10
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let client = await Client(session: session, host: Self.url(ollamaUrl))
        // Use the Ollama Swift client to list models and map to ProviderModel
        let names = try await client.listModels().models.map(\.name)
        return names.map { ProviderModel(model: $0, id: $0) }
    }
    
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
    
    func chatStream(_ model: String, _ prompt: String, systemInstructions: String = AppleScriptSystemPrompt.withCurrentMacOSVersion, images: [ModelGenerationImage] = [], purpose: ModelGenerationPurpose = .chat) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        let client = await MainActor.run { getOrCreateClient() }
        let modelID = Model.ID(rawValue: model) ?? "gpt-oss"
        if !images.isEmpty, let info = try? await client.showModel(modelID), !info.capabilities.contains(.vision) {
            throw ModelRequestFailure.imageUnsupported
        }
        let stream = try await MainActor.run {
            try client.chatStream(
                model: modelID,
                messages: [
                    .system(systemInstructions),
                    .user(prompt, images: images.isEmpty ? nil : images.map(\.data))
                ],
                think: purpose.ollamaThink(hasImages: !images.isEmpty)
            )
        }
        
        return AsyncThrowingStream { continuation in
            let worker = Task {
                var finalText = ""
                
                do {
                    for try await response in stream {
                        if let thinking = response.message.thinking, !thinking.isEmpty {
                            continuation.yield(.thinkingDelta(thinking))
                        }
                        
                        let delta = response.message.content
                        if !delta.isEmpty {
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
}
