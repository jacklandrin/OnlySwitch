import CodexKit
import Foundation
import Testing
@testable import OnlyAgent

struct ModelRequestFailureTests {
    @Test(arguments: [
        (401, "", ModelRequestFailure.missingCredentials),
        (403, "", .missingCredentials),
        (408, "", .timedOut),
        (504, "", .timedOut),
        (429, "Rate limit reached for requests", .rateLimited),
        (429, "You exceeded your current quota, please retry in 20s", .rateLimited),
        (503, "", .rateLimited),
        (529, "overloaded_error", .rateLimited),
        (429, #"{"error":{"type":"usage_limit_reached"}}"#, .usageLimitReached),
        (429, "insufficient_quota", .usageLimitReached),
        (429, "Your prepayment credits are depleted.", .usageLimitReached),
        (400, "Your credit balance is too low to access the API. Images are not affected.", .usageLimitReached),
        (402, "", .usageLimitReached),
        (400, "Invalid content type. image_url is only supported by certain models.", .imageUnsupported),
        (404, "No endpoints found that support image input", .imageUnsupported),
        (400, "max_tokens is too large", .other),
        (500, "image backend crashed", .other),
    ])
    func classifiesResponses(status: Int, body: String, expected: ModelRequestFailure) {
        #expect(ModelRequestFailure.classify(status: status, body: body) == expected)
    }

    @Test func classifiesErrors() {
        #expect(ModelRequestFailure(OpenAIError.uninitialized) == .missingCredentials)
        #expect(ModelRequestFailure(GeminiError.uninitialized) == .missingCredentials)
        #expect(ModelRequestFailure(ClaudeError.uninitialized) == .missingCredentials)
        #expect(ModelRequestFailure(CodexError.uninitialized) == .missingCredentials)
        #expect(ModelRequestFailure(ClaudeError.requestFailed(status: 401, body: "")) == .missingCredentials)
        #expect(ModelRequestFailure(URLError(.timedOut)) == .timedOut)
        #expect(ModelRequestFailure(ModelRequestFailure.imageUnsupported) == .imageUnsupported)
        #expect(ModelRequestFailure(ClaudeError.invalidResponse) == .other)
        for (code, message, expected) in [
            ("responses_http_status_429", #"failed with status 429: {"error":{"type":"usage_limit_reached"}}"#, ModelRequestFailure.usageLimitReached),
            ("responses_http_status_429", "failed with status 429: slow down", .rateLimited),
            ("responses_stream_failed", "Rate limit reached for this model", .rateLimited),
            ("responses_stream_failed", "The usage limit has been reached", .usageLimitReached),
            ("responses_stream_failed", "Something broke", .other),
        ] {
            #expect(ModelRequestFailure(AgentRuntimeError(code: code, message: message)) == expected)
        }
    }

    @Test func destinationNamesTheConfiguredHost() {
        func make(_ provider: ModelProvider, openAI: String = "api.openai.com", ollama: String = "http://localhost:11434") -> ModelDestination {
            .make(provider: provider, openAIHost: openAI, ollamaURL: ollama)
        }
        #expect(make(.openai).displayName == "OpenAI (api.openai.com)")
        #expect(make(.openai, openAI: "https://proxy.example/v1").displayName == "OpenAI (proxy.example)")
        #expect(make(.ollama).displayName == "Ollama (localhost:11434)")
        #expect(make(.claude) == ModelDestination(id: "claude", displayName: "Claude"))
        #expect(make(.openai).id != make(.openai, openAI: "proxy.example").id)
    }
}
