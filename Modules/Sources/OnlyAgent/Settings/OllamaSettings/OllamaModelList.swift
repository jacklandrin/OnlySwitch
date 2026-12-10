//
//  OllamaModelList.swift
//  Modules
//

import Extensions
import Foundation
import OSLog

/// Resolves the Ollama models offered in Only Agent's picker.
///
/// The live list from the Ollama server wins and refreshes the cache, so
/// models pulled after the settings page was last opened still show up.
/// When the server is unreachable, the cached list is used instead.
enum OllamaModelList {
    static func load(
        fetch: @Sendable () async throws -> [ProviderModel],
        cached: [OllamaTag],
        save: ([OllamaTag]) -> Void
    ) async -> [String] {
        do {
            let live = try await fetch()
            save(live.ollamaTags)
            return live.map(\.model)
        } catch {
            Logger.onlyAgentDebug.warning("Loading Ollama models failed, using cached list: \(error)")
            return cached.map(\.model)
        }
    }
}
