//
//  ClaudeService.swift
//  Modules
//
//  Created by Louis Saks on 23.06.26.
//

import Sharing
import Foundation

final class ClaudeLive: Sendable {
    private static let apiURL = URL(string: "https://api.anthropic.com/v1/messages")!
    private static let anthropicVersion = "2023-06-01"

    @Sendable
    func setAPIKey(_ key: String) {
        @Shared(.claudeAPIKey) var apiKeyShared: String = ""
        guard !key.isEmpty else { return }
        $apiKeyShared.withLock { $0 = key }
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
    func chatStream(_ model: String, _ prompt: String, systemInstructions: String = AppleScriptSystemPrompt.withCurrentMacOSVersion, maximumOutputTokens: Int = 1024, images: [ModelGenerationImage] = []) async throws -> AsyncThrowingStream<ModelStreamEvent, Error> {
        @Shared(.claudeAPIKey) var apiKeyShared: String = ""
        let apiKey: String = apiKeyShared

        guard !apiKey.isEmpty else {
            throw ClaudeError.uninitialized
        }

        var request = URLRequest(url: ClaudeLive.apiURL)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(ClaudeLive.anthropicVersion, forHTTPHeaderField: "anthropic-version")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body: [String: Any] = [
            "model": model,
            "max_tokens": maximumOutputTokens,
            "system": systemInstructions,
            "messages": [["role": "user", "content": Self.userContent(prompt: prompt, images: images)]],
            "stream": true
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let requestToSend = request

        return AsyncThrowingStream { continuation in
            let worker = Task { [requestToSend] in
                do {
                    let (asyncBytes, response) = try await URLSession.shared.bytes(for: requestToSend)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: ClaudeError.invalidResponse)
                        return
                    }
                    guard httpResponse.statusCode == 200 else {
                        // Bounded: only used to classify the failure, never shown or logged.
                        var body = Data()
                        for try await byte in asyncBytes.prefix(4096) { body.append(byte) }
                        continuation.finish(throwing: ClaudeError.requestFailed(
                            status: httpResponse.statusCode, body: String(decoding: body, as: UTF8.self)
                        ))
                        return
                    }

                    var finalText = ""
                    for try await line in asyncBytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let jsonString = String(line.dropFirst(6))
                        guard jsonString != "[DONE]",
                              let data = jsonString.data(using: .utf8),
                              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              let eventType = json["type"] as? String,
                              eventType == "content_block_delta",
                              let delta = json["delta"] as? [String: Any],
                              (delta["type"] as? String) == "text_delta",
                              let text = delta["text"] as? String,
                              !text.isEmpty
                        else { continue }

                        finalText += text
                        continuation.yield(.contentDelta(text))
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

    static func userContent(prompt: String, images: [ModelGenerationImage]) -> Any {
        guard !images.isEmpty else { return prompt }
        let blocks: [[String: Any]] = images.map { image in
            ["type": "image", "source": [
                "type": "base64", "media_type": image.mimeType, "data": image.data.base64EncodedString(),
            ]]
        }
        return blocks + [["type": "text", "text": prompt]]
    }

    @Sendable
    func test() async -> Bool {
        do {
            let _ = try await chat("claude-haiku-4-5-20251001", "Hello")
            return true
        } catch {
            return false
        }
    }
}

public enum ClaudeError: Error {
    case uninitialized
    case invalidResponse
    case requestFailed(status: Int, body: String)
}
