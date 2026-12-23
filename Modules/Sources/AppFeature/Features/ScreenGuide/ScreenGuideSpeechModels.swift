import AVFoundation
import ScreenGuide
import Speech

/// Apple's on-device recognizers. Nothing here can use a server.
@available(macOS 26.0, *)
enum ScreenGuideSpeechModels {
    enum Module: Sendable {
        case speech(SpeechTranscriber)
        case dictation(DictationTranscriber)

        init(_ locale: ScreenGuideSpeechLocale) {
            let identifier = Locale(identifier: locale.identifier)
            switch locale.engine {
            case .speech:
                self = .speech(SpeechTranscriber(
                    locale: identifier, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: []
                ))
            case .dictation:
                self = .dictation(DictationTranscriber(
                    locale: identifier, contentHints: [.shortForm], transcriptionOptions: [.punctuation],
                    reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []
                ))
            }
        }

        var module: any SpeechModule {
            switch self {
            case let .speech(module): module
            case let .dictation(module): module
            }
        }

        /// Reports the text so far, and returns all of it once the analyzer has finished.
        func transcript(onText: @Sendable (String) -> Void) async throws -> String {
            switch self {
            case let .speech(module): try await Self.collect(module.results, text: \.text, onText: onText)
            case let .dictation(module): try await Self.collect(module.results, text: \.text, onText: onText)
            }
        }

        private static func collect<Results: AsyncSequence & Sendable>(
            _ results: Results, text: (Results.Element) -> AttributedString, onText: @Sendable (String) -> Void
        ) async throws -> String where Results.Element: SpeechModuleResult {
            var final = "", volatile = ""
            for try await result in results {
                let part = String(text(result).characters)
                if result.isFinal { final += part; volatile = "" } else { volatile = part }
                onText(final + volatile)
            }
            // Finishing makes every volatile result final.
            return final
        }
    }

    static func supportedLocales() async -> [String] {
        let all = await identifiers(SpeechTranscriber.supportedLocales) + identifiers(DictationTranscriber.supportedLocales)
        // "mul" is a mixture of languages, not one to choose.
        return Set(all).filter { !$0.hasPrefix("mul") }.sorted()
    }

    static func readiness(choice: String?, appLanguage: String) async -> ScreenGuideVoiceReadiness {
        let speech = SpeechTranscriber.isAvailable ? await identifiers(SpeechTranscriber.supportedLocales) : []
        guard let locale = ScreenGuideSpeechLocalePicker.pick(
            choice: choice, appLanguage: appLanguage, macRegion: Locale.current.region?.identifier,
            speech: speech, dictation: await identifiers(DictationTranscriber.supportedLocales)
        ) else { return .unsupported }
        let installed = switch locale.engine {
        case .speech: await identifiers(SpeechTranscriber.installedLocales)
        case .dictation: await identifiers(DictationTranscriber.installedLocales)
        }
        // A language another app installed still has to be reserved, which does not download anything.
        guard installed.contains(locale.identifier), (try? await reserve(locale)) != nil,
              await AssetInventory.status(forModules: [Module(locale).module]) == .installed
        else { return .needsDownload(locale) }
        return .ready(locale)
    }

    static func download(_ locale: ScreenGuideSpeechLocale) -> AsyncThrowingStream<Double, any Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await reserve(locale)
                    if let request = try await AssetInventory.assetInstallationRequest(supporting: [Module(locale).module]) {
                        let polling = Task {
                            while !Task.isCancelled {
                                continuation.yield(request.progress.fractionCompleted)
                                try await Task.sleep(for: .milliseconds(250))
                            }
                        }
                        defer { polling.cancel() }
                        try await request.downloadAndInstall()
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Only one language is in use, and the system allows an app five at a time.
    private static func reserve(_ locale: ScreenGuideSpeechLocale) async throws {
        let wanted = Locale(identifier: locale.identifier)
        for other in await AssetInventory.reservedLocales where other.identifier(.bcp47) != locale.identifier {
            await AssetInventory.release(reservedLocale: other)
        }
        try await AssetInventory.reserve(locale: wanted)
    }

    private static func identifiers(_ locales: [Locale]) -> [String] { locales.map { $0.identifier(.bcp47) } }
}
