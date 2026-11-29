// OpenFoodJournal — Onboarding steps shared by the candidate designs
// AGPL-3.0 License

#if DEBUG || PREVIEW
import SwiftUI

// MARK: - AI provider key

/// Form sections for the optional AI provider key. Keeps the App Store
/// 5.1.2(i) disclosure visible next to the key field.
struct OnboardingAIKeySections: View {
    @AppStorage(AIProviderSettings.providerKey) private var providerRawValue: String =
        AIProviderSettings.defaultProvider.rawValue
    @Binding var savedProviders: Set<AIProvider>
    @State private var saveFailed = false

    @State private var keyText = ""
    @FocusState private var keyFieldFocused: Bool

    private var provider: AIProvider {
        let stored = AIProvider(rawValue: providerRawValue) ?? .gemini
        // The OpenAI-compatible provider also needs a base URL, so it is
        // configured in Settings; onboarding offers the two turn-key choices.
        return AIProvider.onboardingChoices.contains(stored) ? stored : .gemini
    }

    private var keyURL: URL {
        URL(string: provider == .openRouter ? "https://openrouter.ai/keys" : "https://aistudio.google.com/apikey")!
    }

    var body: some View {
        Section {
            Picker("Provider", selection: Binding(get: { provider.rawValue }, set: { providerRawValue = $0 })) {
                ForEach(AIProvider.onboardingChoices) { choice in
                    Text(choice.displayName).tag(choice.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("Photo and label scans use your provider key. You can use the Food Bank, barcode lookup and manual entry without one.")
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
                Link(destination: keyURL) {
                    Label(
                        provider == .openRouter ? "Manage OpenRouter Keys" : "Get a Gemini API Key",
                        systemImage: "safari"
                    )
                }
            }
        } footer: {
            Label {
                Text("When you scan food, your photo is sent directly to the selected AI provider for analysis. No other personal data is shared.")
                    .foregroundStyle(Color.primary)
            } icon: {
                Image(systemName: "info.circle")
            }
            .font(.footnote)
            .padding(.top, OFJSpace.s4)
        }
        .animation(.spring(duration: OFJMotion.standardDuration), value: savedProviders)
        .onChange(of: providerRawValue) { keyText = "" }
        .alert("Couldn’t save API key", isPresented: $saveFailed) { Button("OK") {} }
        .onAppear {
            if KeychainService.hasGeminiAPIKey { savedProviders.insert(.gemini) }
            if KeychainService.hasOpenRouterAPIKey { savedProviders.insert(.openRouter) }
        }
    }

    private func saveKey() {
        let key = keyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        guard KeychainService.save(key, for: provider.keychainAccount) else {
            saveFailed = true
            return
        }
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

#endif
