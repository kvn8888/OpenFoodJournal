import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct FoodIconGenerationDefaultsTests {
    private func withDefaults(_ test: (UserDefaults, String) throws -> Void) throws {
        let suite = "FoodIconDefaults-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try test(defaults, suite)
    }

    private func apply(
        _ defaults: UserDefaults, _ suite: String,
        account: String? = nil, saved: Set<String>
    ) -> Bool {
        FoodBankEmojiSettings.initializeIconDefaults(
            in: defaults, domain: suite, newlySavedAccount: account,
            hasCredential: { saved.contains($0) }
        )
    }

    @Test func freshOpenAIKeyEnablesImagesWithoutTreatingRegisteredFalseAsOptOut() throws {
        try withDefaults { defaults, suite in
            defaults.register(defaults: [
                FoodBankEmojiSettings.autoGenerateKey: false,
                FoodBankEmojiSettings.useGeneratedIconImagesKey: false,
                AIProviderSettings.foodIconImageProviderKey: FoodIconImageProvider.gemini.rawValue
            ])
            let account = KeychainService.openAIAPIKeyAccount
            let changed = apply(defaults, suite, account: account, saved: [account])
            #expect(changed)
            #expect(defaults.bool(forKey: FoodBankEmojiSettings.autoGenerateKey))
            #expect(defaults.bool(forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey))
            #expect(FoodIconImageProvider.stored(in: defaults) == .openAI)
            #expect(!apply(defaults, suite, account: account, saved: [account]))
        }
    }

    @Test func noCredentialOrUnrelatedCredentialNeverEnablesOrSelectsAnImageProvider() throws {
        try withDefaults { defaults, suite in
            // UserDefaults registration domains can be shared between suites.
            // Check the persisted domain, not the effective fallback value.
            defaults.register(defaults: [
                AIProviderSettings.foodIconImageProviderKey: FoodIconImageProvider.gemini.rawValue
            ])
            #expect(!apply(defaults, suite, saved: []))
            for account in [KeychainService.anthropicAPIKeyAccount, KeychainService.openRouterAPIKeyAccount,
                            KeychainService.tavilyAPIKeyAccount, KeychainService.openAICompatibleAPIKeyAccount] {
                #expect(!apply(defaults, suite, account: account, saved: [account]))
            }
            #expect(FoodBankEmojiSettings.storedGenerationPreference(in: defaults, domain: suite) == nil)
            // A newly entered research key never uses another saved key to
            // activate image defaults as an unrelated side effect.
            #expect(!apply(defaults, suite, account: KeychainService.tavilyAPIKeyAccount,
                           saved: [KeychainService.tavilyAPIKeyAccount, KeychainService.openAIAPIKeyAccount]))
            let persisted = defaults.persistentDomain(forName: suite) ?? [:]
            #expect(!persisted.keys.contains(FoodBankEmojiSettings.autoGenerateKey))
            #expect(!persisted.keys.contains(FoodBankEmojiSettings.useGeneratedIconImagesKey))
            #expect(!persisted.keys.contains(AIProviderSettings.foodIconImageProviderKey))
            #expect(defaults.string(forKey: AIProviderSettings.foodIconImageProviderKey) == FoodIconImageProvider.gemini.rawValue)
        }
    }

    @Test func existingDirectCredentialEnablesUnsetPreferencesAndPrefersAssistantWhenSuitable() throws {
        try withDefaults { defaults, suite in
            defaults.set(AssistantProvider.gemini.rawValue, forKey: AIProviderSettings.assistantProviderKey)
            #expect(apply(defaults, suite, saved: [KeychainService.geminiAPIKeyAccount, KeychainService.openAIAPIKeyAccount]))
            #expect(FoodIconImageProvider.stored(in: defaults) == .gemini)
        }
    }

    @Test func explicitOffAndEmojiModeAreNeverOverwritten() throws {
        try withDefaults { defaults, suite in
            let account = KeychainService.openAIAPIKeyAccount
            defaults.set(false, forKey: FoodBankEmojiSettings.autoGenerateKey)
            #expect(!apply(defaults, suite, account: account, saved: [account]))
            #expect(!defaults.bool(forKey: FoodBankEmojiSettings.autoGenerateKey))
            defaults.removeObject(forKey: FoodBankEmojiSettings.autoGenerateKey)
            defaults.set(false, forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey)
            #expect(!apply(defaults, suite, account: account, saved: [account]))
            defaults.removeObject(forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey)
            defaults.set(true, forKey: FoodBankEmojiSettings.autoGenerateKey)
            #expect(!apply(defaults, suite, account: account, saved: [account]))
            #expect(!defaults.bool(forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey))
        }
    }

    @Test func explicitSelectedProviderIsNotSwitchedAndCustomRequiresValidEndpoint() throws {
        try withDefaults { defaults, suite in
            defaults.set(FoodIconImageProvider.gemini.rawValue, forKey: AIProviderSettings.foodIconImageProviderKey)
            #expect(!apply(defaults, suite, account: KeychainService.openAIAPIKeyAccount,
                           saved: [KeychainService.openAIAPIKeyAccount]))
            #expect(FoodIconImageProvider.stored(in: defaults) == .gemini)

            defaults.set(FoodIconImageProvider.openAICompatible.rawValue, forKey: AIProviderSettings.foodIconImageProviderKey)
            defaults.set("invalid", forKey: AIProviderSettings.openAICompatibleBaseURLKey)
            let account = KeychainService.openAICompatibleAPIKeyAccount
            #expect(!apply(defaults, suite, account: account, saved: [account]))
            defaults.set("https://example.com/v1", forKey: AIProviderSettings.openAICompatibleBaseURLKey)
            #expect(apply(defaults, suite, account: account, saved: [account]))
            #expect(defaults.bool(forKey: FoodBankEmojiSettings.autoGenerateKey))
        }
    }

    @Test func backupRoundTripsExplicitDisableAndOldBackupStaysUnspecified() throws {
        let original = AppSettingsRecord(
            useProModel: false, useGeneratedFoodIconImages: true,
            autoGenerateFoodIcons: false, offContributeEnabled: false
        )
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(AppSettingsRecord.self, from: data)
        #expect(restored.autoGenerateFoodIcons == false)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "autoGenerateFoodIcons")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        #expect(try JSONDecoder().decode(AppSettingsRecord.self, from: legacyData).autoGenerateFoodIcons == nil)
    }
}
