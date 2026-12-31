import Foundation

/// Many services speak OpenAI's protocol at an address of their own.
enum OpenAIAddress {
    /// What requests are sent to, without a slash at the end. People paste addresses with and without scheme, version and path.
    static func base(_ host: String) -> String {
        var address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty { address = "api.openai.com" }
        if !address.contains("://") { address = "https://\(address)" }
        for ending in ["/", "/chat/completions", "/responses", "/models", "/"] {
            while address.hasSuffix(ending) { address.removeLast(ending.count) }
        }
        let path = URL(string: address)?.path ?? ""
        if isOpenRouter(address), path.isEmpty { address += "/api" }
        return path.contains(/\/v[0-9]/) ? address : address + "/v1"
    }

    static func isOpenRouter(_ address: String) -> Bool { URL(string: address)?.host?.lowercased() == "openrouter.ai" }

    static func isTrustedRouter(_ address: String) -> Bool { URL(string: address)?.host?.lowercased() == "api.trustedrouter.com" }

    static func isMartLLM(_ address: String) -> Bool { URL(string: address)?.host?.lowercased() == "api.martllm.com" }

    static func isAIAPI(_ address: String) -> Bool { URL(string: address)?.host?.lowercased() == "api.aiapi.network" }

    /// TrustedRouter, MartLLM and AI API show usage by app under this name.
    static func headers(_ host: String) -> [String: String] {
        let address = base(host)
        return isTrustedRouter(address) || isMartLLM(address) || isAIAPI(address) ? ["X-Title": "OnlySwitch"] : [:]
    }
}

struct OpenAICompatibleServer: Sendable {
    /// The body and the status of the answer.
    var send: @Sendable (URLRequest) async throws -> (Data, Int)

    static let live = Self { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    /// Empty when the service has no list.
    func models(host: String, key: String) async throws -> [String] {
        struct List: Decodable {
            struct Model: Decodable {
                let id: String
                let type: String?

                enum CodingKeys: CodingKey { case id, type }

                init(from decoder: any Decoder) throws {
                    let container = try decoder.container(keyedBy: CodingKeys.self)
                    id = try container.decode(String.self, forKey: .id)
                    // Other services may use this field for something else.
                    type = try? container.decode(String.self, forKey: .type)
                }
            }
            let data: [Model]
        }
        let (data, status) = try await answer("models", host: host, key: key)
        if status == 404 || status == 405 { return [] }
        try Self.accept(data, status)
        guard let list = try? JSONDecoder().decode(List.self, from: data) else { throw ModelRequestFailure.other }
        // AI API also lists models for images, sound and video.
        let isAIAPI = OpenAIAddress.isAIAPI(OpenAIAddress.base(host))
        return Set(list.data.filter { !isAIAPI || $0.type == "text" }.map(\.id)).sorted()
    }

    /// Does not need the name of a model, which differs from service to service.
    func check(host: String, key: String) async throws {
        // OpenRouter and TrustedRouter list their models for anyone.
        let address = OpenAIAddress.base(host)
        let path = OpenAIAddress.isOpenRouter(address) || OpenAIAddress.isTrustedRouter(address) ? "key" : "models"
        let (data, status) = try await answer(path, host: host, key: key)
        try Self.accept(data, status)
    }

    private func answer(_ path: String, host: String, key: String) async throws -> (Data, Int) {
        guard let url = URL(string: "\(OpenAIAddress.base(host))/\(path)") else { throw ModelRequestFailure.other }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        for (field, value) in OpenAIAddress.headers(host) { request.setValue(value, forHTTPHeaderField: field) }
        return try await send(request)
    }

    private static func accept(_ data: Data, _ status: Int) throws {
        guard status != 200 else { return }
        throw ModelRequestFailure.classify(status: status, body: String(decoding: data.prefix(4096), as: UTF8.self))
    }
}
