import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantProviderDefaultsTests {
    @Test func freshInstallKeepsOpenAIAfterScanSetup() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        AssistantProvider.initializeSelection(in: defaults)
        #expect(AssistantProvider.allCases.first == .openAI)
        #expect(AIProvider.stored(in: defaults) == .gemini)
        defaults.set(AIProvider.openRouter.rawValue, forKey: AIProviderSettings.providerKey)
        AssistantProvider.initializeSelection(in: defaults)
        #expect(AssistantProvider.stored(in: defaults) == .openAI)
        #expect(AIProviderSettings.openAIFastModel(in: defaults) == "gpt-6.1-terra")
        #expect(AIProviderSettings.openAISmartModel(in: defaults) == "gpt-6.2-sol")
    }

    @Test func legacyAndExplicitChoicesSurviveInitialization() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        defaults.set("openRouter", forKey: AIProviderSettings.providerKey)
        AssistantProvider.initializeSelection(in: defaults)
        #expect(AssistantProvider.stored(in: defaults) == .openRouter)
        defaults.set("anthropic", forKey: AIProviderSettings.assistantProviderKey)
        defaults.set("my-pinned-model", forKey: AIProviderSettings.openAISmartModelKey)
        AssistantProvider.initializeSelection(in: defaults)
        #expect(AssistantProvider.stored(in: defaults) == .anthropic)
        #expect(AIProviderSettings.openAISmartModel(in: defaults) == "my-pinned-model")
    }
}
