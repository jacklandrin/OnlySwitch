import Dependencies
import Testing
@testable import OnlyAgent

struct AgentModelListTests {
    @available(macOS 26.0, *)
    @Test func listsTheModelsOfEveryProvider() async {
        let client = withDependencies {
            $0.modelProviderService.models = { [ProviderModel(model: "\($0.rawValue)-model")] }
        } operation: {
            AgentConversationClient.liveValue
        }
        let models = await client.availableModels()
        #expect(Set(models.keys) == Set(ModelProvider.allCases))
        #expect(models[.claude] == ["claude-model"])
    }
}
