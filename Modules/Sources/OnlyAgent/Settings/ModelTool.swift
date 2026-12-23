//
//  ModelTool.swift
//  Modules
//
//  Created by Bo Liu on 06.12.25.
//

public enum ModelProvider: String, CaseIterable, Codable, Sendable {
    case ollama
    case openai
    case codex
    case gemini
    case claude

    public var displayName: String {
        switch self {
        case .ollama: "Ollama"
        case .openai: "OpenAI"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .claude: "Claude"
        }
    }
}

public enum ModelStreamEvent: Sendable, Equatable {
    case thinkingDelta(String)
    case contentDelta(String)
    case completed(finalText: String)
}

protocol ModelTool {
    func call(arguments: ToolArguments) async throws -> String
}

public protocol AIModel: Sendable {
    var model: String { get }
    var id: String { get }
}

struct ToolArguments {
    let prompt: String
    let model: String
}

public struct ProviderModel: Sendable {
    public var model: String
    public var id: String

    public init(model: String) {
        self.model = model
        self.id = model
    }

    public init(model: String, id: String) {
        self.model = model
        self.id = id
    }
}
