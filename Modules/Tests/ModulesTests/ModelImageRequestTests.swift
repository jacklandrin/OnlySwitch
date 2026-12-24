import Foundation
import Testing
@testable import OnlyAgent

struct ModelImageRequestTests {
    private let image = ModelGenerationImage(data: Data([0xFF, 0xD8, 0xFF]), mimeType: "image/jpeg")

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    @Test func requestsCarryNoImagesByDefault() {
        let request = ModelGenerationRequest(
            provider: .claude, model: "m", purpose: .agent, systemInstructions: "", prompt: "", maximumOutputTokens: 1
        )
        #expect(request.images.isEmpty)
    }

    @Test func openAIEncodesTheImageAsADataURL() throws {
        let text = try json(OpenAILive.userMessage(prompt: "Q", images: [image]))
        #expect(text.contains("\"image_url\""))
        #expect(text.contains("data:image/jpeg;base64,/9j/"))
        #expect(text.contains("\"Q\""))
    }

    @Test func openAIKeepsPlainTextWithoutImages() throws {
        let text = try json(OpenAILive.userMessage(prompt: "Q", images: []))
        #expect(text == #"{"content":"Q","role":"user"}"#)
    }

    @Test func geminiEncodesInlineData() throws {
        let text = try json(GeminiLive.userContent(prompt: "Q", images: [image]))
        #expect(text.contains("inlineData"))
        #expect(text.contains("image/jpeg"))
        #expect(text.contains("/9j/"))
    }

    @Test func claudePutsTheImageBlockBeforeTheText() throws {
        let blocks = try #require(ClaudeLive.userContent(prompt: "Q", images: [image]) as? [[String: Any]])
        #expect(blocks.map { $0["type"] as? String } == ["image", "text"])
        let source = try #require(blocks[0]["source"] as? [String: String])
        #expect(source == ["type": "base64", "media_type": "image/jpeg", "data": "/9j/"])
        #expect(ClaudeLive.userContent(prompt: "Q", images: []) as? String == "Q")
    }

    /// A Screen Guide request can go without a picture, and Ollama refuses `think` for models that cannot.
    @Test func ollamaIsNeverAskedToThinkForScreenGuide() {
        for purpose in [ModelGenerationPurpose.chat, .agent, .aphrodite, .screenGuide] {
            #expect(purpose.ollamaThink(hasImages: true) == nil)
        }
        #expect(ModelGenerationPurpose.screenGuide.ollamaThink(hasImages: false) == nil)
        for purpose in [ModelGenerationPurpose.chat, .agent, .aphrodite] {
            #expect(purpose.ollamaThink(hasImages: false) == true)
        }
    }

    @Test func onlyScreenGuideAvoidsPersistentCodexThreads() {
        #expect(ModelGenerationPurpose.screenGuide.usesTransientCodexRuntime)
        for purpose in [ModelGenerationPurpose.chat, .agent, .aphrodite] {
            #expect(!purpose.usesTransientCodexRuntime)
        }
    }
}
