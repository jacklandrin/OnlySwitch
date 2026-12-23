import AIProxy
import CodexKit
import Foundation
import Ollama

/// Why a model request failed, in terms a feature can explain. Carries no provider text.
public enum ModelRequestFailure: Error, Equatable, Sendable {
    case missingCredentials
    case imageUnsupported
    case timedOut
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
        switch status {
        case 401, 403: return .missingCredentials
        case 408, 504: return .timedOut
        case 400, 404, 415, 422:
            let text = body.lowercased()
            return ["image", "vision", "multimodal"].contains(where: text.contains) ? .imageUnsupported : .other
        default: return .other
        }
    }

    private static func classify(codex error: AgentRuntimeError) -> Self {
        if ["unauthorized", "signed_out"].contains(error.code) { return .missingCredentials }
        let prefix = "responses_http_status_"
        guard error.code.hasPrefix(prefix), let status = Int(error.code.dropFirst(prefix.count)) else { return .other }
        return classify(status: status, body: error.message)
    }
}
