import AIProxy
import CodexKit
import Foundation
import Ollama

/// Why a model request failed, in terms a feature can explain. Carries no provider text.
public enum ModelRequestFailure: Error, Equatable, Sendable {
    case missingCredentials
    case imageUnsupported
    case timedOut
    /// Too many requests at the moment, or a service that is overloaded. Asking again later can work.
    case rateLimited
    /// What the account may use is used up.
    case usageLimitReached
    case other
}

public extension ModelRequestFailure {
    init(_ error: any Error) {
        switch error {
        case let failure as ModelRequestFailure:
            self = failure
        case is OpenAIError, is CodexError, GeminiError.uninitialized, ClaudeError.uninitialized:
            self = .missingCredentials
        case let ClaudeError.requestFailed(status, body):
            self = Self.classify(status: status, body: body)
        case let AIProxyError.unsuccessfulRequest(status, body):
            self = Self.classify(status: status, body: body)
        case let Client.Error.responseError(response, detail):
            self = Self.classify(status: response.statusCode, body: detail)
        case let error as AgentRuntimeError:
            self = Self.classify(codex: error)
        case let error as URLError where error.code == .timedOut:
            self = .timedOut
        default:
            self = .other
        }
    }
}

extension ModelRequestFailure {
    static func classify(status: Int, body: String) -> Self {
        if [400, 402, 403, 429].contains(status), isLimitUsedUp(body) { return .usageLimitReached }
        switch status {
        case 401, 403: return .missingCredentials
        case 408, 504: return .timedOut
        case 402: return .usageLimitReached
        case 429, 503, 529: return .rateLimited
        case 400, 404, 415, 422:
            let text = body.lowercased()
            // Gemini's answer to a wrong key.
            if text.contains("api_key_invalid") || text.contains("api key not valid") { return .missingCredentials }
            return ["image", "vision", "multimodal"].contains(where: text.contains) ? .imageUnsupported : .other
        default: return .other
        }
    }

    /// Not "quota" alone, which Gemini also says when there were too many requests in one minute.
    private static func isLimitUsedUp(_ body: String) -> Bool {
        let text = body.lowercased()
        return [
            "usage_limit", "usage limit", "usage_not_included", "insufficient_quota", "credit balance", "credits are depleted",
            "spend_limit", "spending cap",
        ].contains(where: text.contains)
    }

    private static func classify(codex error: AgentRuntimeError) -> Self {
        if ["unauthorized", "signed_out"].contains(error.code) { return .missingCredentials }
        // The service can also say so after it accepted the request. Only the message is left then.
        if error.code == "responses_stream_failed" {
            let text = error.message.lowercased()
            if isLimitUsedUp(text) { return .usageLimitReached }
            return ["rate limit", "rate_limit", "overloaded"].contains(where: text.contains) ? .rateLimited : .other
        }
        let prefix = "responses_http_status_"
        guard error.code.hasPrefix(prefix), let status = Int(error.code.dropFirst(prefix.count)) else { return .other }
        return classify(status: status, body: error.message)
    }
}
