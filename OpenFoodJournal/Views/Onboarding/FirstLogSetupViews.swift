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
                        .ofjEditableField()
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

/// Optional appearance and image-generation preferences, shared with Settings.
struct FirstLogOtherOptionsView: View {
    @Binding var enableHealth: Bool
    let onFinish: () -> Void
    @AppStorage(JournalPalette.storageKey) private var paletteData = Data()
    @AppStorage(FoodBankEmojiSettings.autoGenerateKey) private var generateIcons = FoodBankEmojiSettings.defaultEnabled
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useImages = FoodBankEmojiSettings.defaultEnabled
    @State private var confirmsReplacement = false

    private var palette: JournalPalette { JournalPalette.read(paletteData) }

    private var weightLossMode: Binding<Bool> {
        Binding {
            JournalGradientPreset.selected(in: palette) == .weightLoss
        } set: { enabled in
            if enabled && JournalGradientPreset.weightLoss.replacesCustomGradient(in: palette) {
                confirmsReplacement = true
            } else {
                apply(enabled ? .weightLoss : .appDefault)
            }
        }
    }

    private var generateImages: Binding<Bool> {
        Binding {
            generateIcons && useImages
        } set: { enabled in
            generateIcons = enabled
            if enabled { useImages = true }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Weight Loss Mode", isOn: weightLossMode)
                    .accessibilityIdentifier("onboarding.weight-loss")
                NavigationLink {
                    JournalBackgroundPresetsPage()
                } label: {
                    LabeledContent("Background gradient", value: JournalGradientPreset.displayName(for: palette))
                }
                .accessibilityIdentifier("onboarding.background-gradient")
            } header: {
                Text("Appearance")
            } footer: {
                VStack(alignment: .leading, spacing: OFJSpace.s8) {
                    Text("Uses green below your calorie goal, a neutral background at your goal, and red above it.")
                    HStack(spacing: OFJSpace.s6) {
                        gradientSample("Below", state: .belowGoal)
                        gradientSample("At goal", state: .goalMet)
                        gradientSample("Above", state: .overGoal)
                    }
                    .accessibilityHidden(true)
                }
            }

            Section {
                Toggle("Generate food images", isOn: generateImages)
                    .accessibilityIdentifier("onboarding.generate-food-images")
            } header: {
                Text("Food Images")
            } footer: {
                Text("Generate icons for newly saved foods with your AI provider’s API key. Image generation may incur API charges.")
            }

            if OFJBuildEnvironment.current == .release {
                Section {
                    Toggle("Sync with Apple Health", isOn: $enableHealth)
                } footer: {
                    Text("If you enable sync, you can choose which nutrition data to share when you finish.")
                }
            }

        }
        .navigationTitle("Other Options")
        .safeAreaInset(edge: .bottom) {
            OnboardingPrimaryButton(title: "Start Journaling", identifier: "onboarding.finish", action: onFinish)
        }
        .confirmationDialog("Replace custom gradient colors?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
            Button("Use Weight Loss Mode") { apply(.weightLoss) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This replaces the custom background colors. Calendar rings and nonzero strength stay unchanged.")
        }
    }

    private func apply(_ preset: JournalGradientPreset) {
        paletteData = preset.applying(to: palette).encoded
    }

    private func gradientSample(_ title: String, state: JournalPalette.State) -> some View {
        Text(title)
            .font(.caption2)
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background {
                JournalCalorieBackground(radiusScale: 0.12, state: state)
                    .environment(\.journalPalette, palette)
                    .clipShape(.rect(cornerRadius: 9))
            }
    }
}
