// OpenFoodJournal — Onboarding steps shared by the candidate designs
// AGPL-3.0 License

import SwiftUI

// MARK: - AI provider key

/// Form sections for the optional AI provider key. Keeps the App Store
/// 5.1.2(i) disclosure visible next to the key field.
struct OnboardingAIKeySections: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @AppStorage(AIProviderSettings.assistantProviderKey) private var providerRawValue: String =
        ""
    @Binding var savedProviders: Set<AssistantProvider>
    @State private var saveFailed = false

    @State private var keyText = ""
    @FocusState private var keyFieldFocused: Bool

    private var provider: AssistantProvider {
        AssistantProvider(rawValue: providerRawValue) ?? AssistantProvider.stored()
    }

    private var keyURL: URL? {
        switch provider {
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .gemini: URL(string: "https://aistudio.google.com/apikey")
        case .openRouter: URL(string: "https://openrouter.ai/keys")
        default: nil
        }
    }

    var body: some View {
        Section {
            Picker("Provider", selection: Binding(get: { provider.rawValue }, set: { providerRawValue = $0 })) {
                ForEach(AssistantProvider.allCases) { choice in
                    Text(choice.displayName).tag(choice.rawValue)
                }
            }
            .pickerStyle(.menu)
            .listRowBackground(Color.clear)
        } footer: {
            Text("Your conversations, food photos, and nutrition labels use this provider. You can use \(foodCollectionName.title), barcode lookup and manual entry without one.")
        }

        Section {
            if savedProviders.contains(provider) {
                Label("\(provider.displayName) key saved", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("onboarding.key.saved")
            } else {
                HStack {
                    SecureField("Paste API key", text: $keyText)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($keyFieldFocused)
                        .submitLabel(.done)
                        .onSubmit(saveKey)
                        .accessibilityIdentifier("onboarding.key.field")
                    if !keyText.isEmpty {
                        Button("Save", action: saveKey)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("onboarding.key.save")
                    }
                }
                if let keyURL {
                    Link("Get a \(provider.displayName) API key", destination: keyURL)
                }
                if provider == .azureOpenAI || provider == .openAICompatible {
                    Text("Configure the endpoint and models in Settings → AI & Models → Assistant.")
                }
            }
        } footer: {
            Label {
                Text("When you send a message, your text and attached photos are shared with the selected provider.")
                    .foregroundStyle(Color.primary)
            } icon: {
                Image(systemName: "info.circle")
            }
            .font(.footnote)
            .padding(.top, OFJSpace.s4)
            if provider == .openAI || provider == .gemini {
                Text("New saved foods get generated icons by default with a suitable image key. Your food name and brand are sent to the image provider and generation may use your API credits. You can turn this off in Settings → \(foodCollectionName.title) → Food Icons. Existing foods are not generated automatically.")
                    .font(.footnote)
            }
        }
        .animation(.spring(duration: OFJMotion.standardDuration), value: savedProviders)
        .onChange(of: providerRawValue) { keyText = "" }
        .alert("Couldn’t save API key", isPresented: $saveFailed) { Button("OK") {} }
        .onAppear {
            savedProviders = Set(AssistantProvider.allCases.filter { KeychainService.apiKey(for: $0) != nil })
        }
    }

    private func saveKey() {
        let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard KeychainService.save(key, for: provider.keychainAccount) else {
            saveFailed = true
            return
        }
        FoodBankEmojiSettings.initializeIconDefaults(newlySavedAccount: provider.keychainAccount)
        keyText = ""
        keyFieldFocused = false
        savedProviders.insert(provider)
    }
}

/// The single primary action pinned to the bottom of an onboarding screen.
struct OnboardingPrimaryButton: View {
    let title: String
    var identifier: String = "onboarding.primary"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, OFJSpace.s6)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .padding(.horizontal, OFJSpace.s20)
        .padding(.bottom, OFJSpace.s8)
        .accessibilityIdentifier(identifier)
    }
}
