// OpenFoodJournal — Food Bank Emoji Settings
// AGPL-3.0 License

import Foundation

enum FoodBankEmojiSettings {
    static let autoGenerateKey = "foodBank.autoGenerateEmojis"
    static let useGeneratedIconImagesKey = "foodBank.useGeneratedIconImages"

    /// The persisted domain distinguishes an explicit choice from registered
    /// defaults (including @AppStorage's legacy false / Gemini fallbacks).
    static func storedGenerationPreference(
        in defaults: UserDefaults = .standard,
        domain: String? = Bundle.main.bundleIdentifier
    ) -> Bool? {
        storedValue(autoGenerateKey, in: defaults, domain: domain) as? Bool
    }

    private static func storedValue(_ key: String, in defaults: UserDefaults, domain: String?) -> Any? {
        if let domain { return defaults.persistentDomain(forName: domain)?[key] }
        return defaults.object(forKey: key)
    }

    /// Initialize *unset* preferences only. This function reads credential
    /// presence, never copies secrets, probes a provider, queues a food or
    /// starts library backfill. A custom endpoint is only eligible if the user
    /// explicitly chose it for images, not merely supplied a chat key.
    @discardableResult
    static func initializeIconDefaults(
        in defaults: UserDefaults = .standard,
        domain: String? = Bundle.main.bundleIdentifier,
        newlySavedAccount: String? = nil,
        hasCredential: (@MainActor (String) -> Bool)? = nil
    ) -> Bool {
        let credentialPresent = hasCredential ?? { account in
            KeychainService.load(for: account)?
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        }
        let auto = storedGenerationPreference(in: defaults, domain: domain)
        let images = storedValue(useGeneratedIconImagesKey, in: defaults, domain: domain) as? Bool
        // Respect every prior opt-out and a preexisting opt-in to emoji-only
        // mode (which historically used the default false image preference).
        guard auto != false, images != false, !(auto == true && images == nil),
              auto == nil || images == nil else { return false }

        func ready(_ provider: FoodIconImageProvider) -> Bool {
            if let newlySavedAccount, provider.keychainAccount != newlySavedAccount { return false }
            guard credentialPresent(provider.keychainAccount) else { return false }
            if provider == .openAICompatible {
                return AIProviderSettings.openAICompatibleBaseURL(in: defaults) != nil
            }
            return true
        }

        if let raw = storedValue(AIProviderSettings.foodIconImageProviderKey, in: defaults, domain: domain) as? String {
            // Never silently switch a user's selected image provider.
            guard let selected = FoodIconImageProvider(rawValue: raw), ready(selected) else { return false }
        } else {
            // Direct OpenAI and Gemini are the existing first-party image
            // integrations; other chat/research credentials are not evidence
            // of image capability. Prefer the configured Assistant if suitable.
            let preferred: FoodIconImageProvider? = switch AssistantProvider.stored(in: defaults) {
            case .openAI: .openAI
            case .gemini: .gemini
            default: nil
            }
            let candidates = [preferred, .openAI, .gemini].compactMap { $0 }
            guard let selected = candidates.first(where: ready) else { return false }
            defaults.set(selected.rawValue, forKey: AIProviderSettings.foodIconImageProviderKey)
        }
        if images == nil { defaults.set(true, forKey: useGeneratedIconImagesKey) }
        if auto == nil { defaults.set(true, forKey: autoGenerateKey) }
        return true
    }
}

/// Domain boundary used by Food Bank mutations to request image generation
/// without coupling persistence callers to Gemini or `ScanService`.
@MainActor
protocol SavedFoodImageGenerationQueuing: AnyObject {
    func enqueueFoodIconImageGeneration(for foodID: UUID)
}

/// Pure policy kept separate from the service so the BYOK default and opt-out behavior is
/// explicit and can be verified without making a provider request.
enum FoodIconGenerationPolicy {
    static func shouldAutomaticallyGenerate(
        isGenerationEnabled: Bool,
        usesGeneratedImages: Bool,
        hasUsableImageBackend: Bool,
        needsGeneratedImage: Bool
    ) -> Bool {
        isGenerationEnabled && usesGeneratedImages && hasUsableImageBackend && needsGeneratedImage
    }
}

/// FIFO bookkeeping for generated Food Bank images. It deduplicates both
/// pending work and the item currently in flight, preventing rapid saves from
/// either dropping or double-generating a food.
struct FoodIconGenerationQueue {
    private(set) var pendingFoodIDs: [UUID] = []
    private(set) var activeFoodID: UUID?

    var pendingCount: Int { pendingFoodIDs.count }
    var outstandingCount: Int { pendingFoodIDs.count + (activeFoodID == nil ? 0 : 1) }
    var isEmpty: Bool { outstandingCount == 0 }

    @discardableResult
    mutating func enqueue(_ foodID: UUID) -> Bool {
        guard activeFoodID != foodID, !pendingFoodIDs.contains(foodID) else {
            return false
        }
        pendingFoodIDs.append(foodID)
        return true
    }

    mutating func beginNext() -> UUID? {
        guard activeFoodID == nil, !pendingFoodIDs.isEmpty else { return nil }
        let foodID = pendingFoodIDs.removeFirst()
        activeFoodID = foodID
        return foodID
    }

    mutating func finishActive() {
        activeFoodID = nil
    }
}
