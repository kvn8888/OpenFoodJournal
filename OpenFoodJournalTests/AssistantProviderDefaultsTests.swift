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
    @Test func automaticFoodIconsFollowAvailableCredentialsAndPreferOpenAI() {
        func resolve(_ assistant: AssistantProvider, _ keys: Set<FoodIconImageProvider>,
                     selection: String? = FoodIconImageProvider.automaticSelection) -> FoodIconImageProvider {
            FoodIconImageProvider.resolve(selection: selection, assistant: assistant, hasKey: keys.contains)
        }
        #expect(resolve(.openAI, []) == .openAI)
        #expect(resolve(.openAI, [.openAI]) == .openAI)
        #expect(resolve(.openAI, [.gemini]) == .gemini)
        #expect(resolve(.gemini, [.gemini, .openAI]) == .gemini)
        #expect(resolve(.openAI, [.gemini, .openAI]) == .openAI)
        #expect(resolve(.anthropic, [.gemini, .openAI]) == .openAI)
        #expect(resolve(.openAICompatible, [.openAICompatible, .openAI]) == .openAICompatible)
        #expect(resolve(.openAI, [.openAI], selection: "gemini") == .gemini)
        #expect(resolve(.gemini, [.gemini], selection: "openAI") == .openAI)
        #expect(resolve(.openAI, [.openAI], selection: nil) == .openAI)
    }

    @Test func foodImageDefaultsRespectSavedOptOuts() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(FoodBankEmojiSettings.generationEnabled(in: defaults))
        #expect(FoodBankEmojiSettings.usesGeneratedImages(in: defaults))
        defaults.set(false, forKey: FoodBankEmojiSettings.autoGenerateKey)
        defaults.set(false, forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey)
        #expect(!FoodBankEmojiSettings.generationEnabled(in: defaults))
        #expect(!FoodBankEmojiSettings.usesGeneratedImages(in: defaults))
    }
}
