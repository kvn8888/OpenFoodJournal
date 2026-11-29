// OpenFoodJournal — Modular Hub Settings: AI & models
// AGPL-3.0 License
//
// Provider-specific inputs, connection tests and key handling match the
// production Settings form; keys are edited on one key page reached from
// every place that needs them.

import SwiftUI
import SwiftData

/// Reads the current provider choices that decide which keys are in use.
private struct SettingsHubAIChoices: DynamicProperty {
    @AppStorage(AIProviderSettings.providerKey) var scanRawValue = AIProviderSettings.defaultProvider.rawValue
    @AppStorage(AIProviderSettings.assistantProviderKey) var assistantRawValue = ""
    @AppStorage(AIProviderSettings.assistantResearchProviderKey) var researchRawValue = AssistantResearchProvider.modelProvider.rawValue
    @AppStorage(FoodBankEmojiSettings.autoGenerateKey) var autoGenerateFoodIcons = false
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) var useGeneratedImages = false
    @AppStorage(AIProviderSettings.foodIconImageProviderKey) var imageProviderRawValue = FoodIconImageProvider.gemini.rawValue

    var usage: SettingsHubAIUsage {
        SettingsHubAIUsage(
            scan: AIProvider(rawValue: scanRawValue) ?? .gemini,
            assistant: AssistantProvider(rawValue: assistantRawValue) ?? AssistantProvider.stored(),
            research: AssistantResearchProvider(rawValue: researchRawValue) ?? .modelProvider,
            iconGenerationEnabled: autoGenerateFoodIcons,
            usesGeneratedImages: useGeneratedImages,
            iconImageProvider: FoodIconImageProvider(rawValue: imageProviderRawValue) ?? .gemini
        )
    }
}

// MARK: - AI & Models hub

struct SettingsHubAIPage: View {
    @Environment(SettingsHubCredentialStatus.self) private var credentials
    @Query private var accumulators: [GeminiCostAccumulator]
    @AppStorage("scan.useProModel") private var useProModel = false
    @AppStorage(AIProviderSettings.chatContextBudgetKey) private var contextRawValue = ChatContextBudget.balanced.rawValue
    private var choices = SettingsHubAIChoices()

    var body: some View {
        let usage = choices.usage
        SettingsHubPage(title: "AI & Models") {
            SettingsHubModule("Capabilities") {
                capability(.scan, "Scanning", "\(usage.scan.displayName) · \(useProModel ? "Pro" : "Lite") model", usage.scanCredential, .scanning, "settings.hub.scanning")
                capability(.assistant, "Assistant", "\(usage.assistant.displayName) · \(context.displayName)", usage.assistantCredential, .assistant, "settings.hub.assistant")
                capability(
                    .research,
                    "Web research",
                    usage.research == .modelProvider ? "Uses the Assistant model's search" : usage.research.displayName,
                    usage.researchCredential,
                    .research,
                    "settings.hub.research"
                )
            }
            SettingsHubModule("Keys in use", footer: "Keys stay in the iOS Keychain on this device and are never exported, mirrored, or logged.") {
                ForEach(usage.credentialsInUse) { credential in
                    SettingsHubKeyStatusRow(credential: credential)
                }
                SettingsHubNavigationRow(
                    icon: .settings,
                    title: "All API keys",
                    value: "\(credentials.saved.count) of \(SettingsHubCredential.allCases.count) saved",
                    route: .keys,
                    identifier: "settings.hub.keys"
                )
            }
            SettingsHubModule("Spend") {
                SettingsHubNavigationRow(
                    icon: .usage,
                    title: "Usage & cost",
                    value: "\(SettingsHubFormat.cost(accumulators.reduce(0) { $0 + $1.totalEstimatedTokenCostUSD })) est.",
                    route: .usage
                )
            }
        }
    }

    private var context: ChatContextBudget {
        ChatContextBudget(rawValue: contextRawValue) ?? .balanced
    }

    private func capability(
        _ icon: SettingsHubIcon,
        _ title: String,
        _ subtitle: String,
        _ credential: SettingsHubCredential?,
        _ route: SettingsHubRoute,
        _ identifier: String
    ) -> some View {
        let readiness = SettingsHubReadiness(credential: credential, saved: credentials.saved)
        return SettingsHubNavigationRow(icon: icon, title: title, subtitle: subtitle, route: route, identifier: identifier) {
            SettingsHubChip(readiness: readiness)
        }
    }
}

/// "<Provider> API key" row showing Saved / Not set; opens the key page.
struct SettingsHubKeyStatusRow: View {
    let credential: SettingsHubCredential
    @Environment(SettingsHubCredentialStatus.self) private var credentials

    var body: some View {
        let saved = credentials.isSaved(credential)
        SettingsHubNavigationRow(
            icon: .key,
            title: "\(credential.displayName) API key",
            route: .key(credential),
            identifier: "settings.hub.key.\(credential.rawValue)"
        ) {
            HStack(spacing: 6) {
                SettingsHubStatusDot(style: saved ? .on : .warning)
                SettingsHubValue(saved ? "Saved" : "Not set")
            }
        }
    }
}

// MARK: - Scanning

struct SettingsHubScanningPage: View {
    @AppStorage(AIProviderSettings.providerKey) private var providerRawValue = AIProviderSettings.defaultProvider.rawValue
    @AppStorage("scan.useProModel") private var useProModel = false
    @AppStorage(AIProviderSettings.openRouterLiteModelKey) private var openRouterLiteModel = AIProviderSettings.defaultOpenRouterLiteModel
    @AppStorage(AIProviderSettings.openRouterProModelKey) private var openRouterProModel = AIProviderSettings.defaultOpenRouterProModel
    @AppStorage(AIProviderSettings.openRouterEmojiModelKey) private var openRouterEmojiModel = AIProviderSettings.defaultOpenRouterEmojiModel
    @AppStorage(AIProviderSettings.openRouterRoutingModeKey) private var routingRawValue = OpenRouterRoutingMode.automatic.rawValue
    @AppStorage(AIProviderSettings.openAICompatibleBaseURLKey) private var compatibleBaseURL = AIProviderSettings.defaultOpenAICompatibleBaseURL
    @AppStorage(AIProviderSettings.openAICompatibleLiteModelKey) private var compatibleLiteModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleProModelKey) private var compatibleProModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleEmojiModelKey) private var compatibleEmojiModel = AIProviderSettings.defaultOpenAICompatibleModel

    var body: some View {
        SettingsHubPage(title: "Scanning") {
            SettingsHubModule("Provider", footer: providerFooter) {
                SettingsHubPickerRow(icon: .scan, title: "Provider", selection: $providerRawValue, identifier: "settings.scan-provider") {
                    ForEach(AIProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                SettingsHubKeyStatusRow(credential: .init(scan: provider))
            }
            switch provider {
            case .gemini:
                EmptyView()
            case .openRouter:
                SettingsHubModule("OpenRouter models", footer: routing.description, iconRows: false) {
                    SettingsHubFieldRow(title: "Lite / label model", text: $openRouterLiteModel)
                    SettingsHubFieldRow(title: "Pro / estimate model", text: $openRouterProModel)
                    SettingsHubFieldRow(title: "Food emoji model", text: $openRouterEmojiModel)
                    SettingsHubPickerRow(title: "Route", selection: $routingRawValue) {
                        ForEach(OpenRouterRoutingMode.allCases) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                }
            case .openAICompatible:
                SettingsHubModule("Endpoint", footer: "Shared by Scanning, the Assistant, and food images when they use OpenAI-Compatible.", iconRows: false) {
                    SettingsHubFieldRow(title: "Base URL (ends in /v1)", text: $compatibleBaseURL, placeholder: "https://api.meta.ai/v1", keyboard: .URL)
                }
                SettingsHubModule("Models", iconRows: false) {
                    SettingsHubFieldRow(title: "Lite / label model", text: $compatibleLiteModel)
                    SettingsHubFieldRow(title: "Pro / estimate model", text: $compatibleProModel)
                    SettingsHubFieldRow(title: "Food emoji model", text: $compatibleEmojiModel)
                }
            }
            SettingsHubModule("Quality", footer: "Food photo scans and calculator OCR use the provider's Pro model. Lite is faster and uses less quota.") {
                SettingsHubToggleRow(icon: .assistant, title: "Use Pro model", isOn: $useProModel)
            }
        }
    }

    private var provider: AIProvider { AIProvider(rawValue: providerRawValue) ?? .gemini }
    private var routing: OpenRouterRoutingMode { OpenRouterRoutingMode(rawValue: routingRawValue) ?? .automatic }

    private var providerFooter: String {
        switch provider {
        case .gemini, .openRouter:
            "Used for food scans, OCR, and generated food emojis. API keys stay in Keychain and are never exported."
        case .openAICompatible:
            "Works with any OpenAI-compatible /chat/completions endpoint — Meta Model API (Muse Spark), LiteLLM, or a self-hosted vLLM server. Models must accept images for scans. API keys stay in Keychain and are never exported."
        }
    }
}

// MARK: - Assistant

struct SettingsHubAssistantPage: View {
    @AppStorage(AIProviderSettings.assistantProviderKey) private var providerRawValue = ""
    @AppStorage(ChatModelPreference.storageKey) private var tierRawValue = ChatModelPreference.fast.rawValue
    @AppStorage(AIProviderSettings.chatContextBudgetKey) private var contextRawValue = ChatContextBudget.balanced.rawValue
    @AppStorage(AIProviderSettings.openRouterLiteModelKey) private var openRouterLiteModel = AIProviderSettings.defaultOpenRouterLiteModel
    @AppStorage(AIProviderSettings.openRouterProModelKey) private var openRouterProModel = AIProviderSettings.defaultOpenRouterProModel
    @AppStorage(AIProviderSettings.openRouterRoutingModeKey) private var routingRawValue = OpenRouterRoutingMode.automatic.rawValue
    @AppStorage(AIProviderSettings.azureEndpointKey) private var azureEndpoint = ""
    @AppStorage(AIProviderSettings.azureSolDeploymentKey) private var azureSolDeployment = ""
    @AppStorage(AIProviderSettings.azureTerraDeploymentKey) private var azureTerraDeployment = ""
    @AppStorage(AIProviderSettings.azureDefaultModelKey) private var azureDefaultModelRawValue = AIProviderSettings.defaultAzureModel.rawValue
    @AppStorage(AIProviderSettings.azureSmartModelKey) private var azureSmartModel = AzureAssistantModel.sol.rawValue
    @AppStorage(AIProviderSettings.azureFastModelKey) private var azureFastModel = AzureAssistantModel.terra.rawValue
    @AppStorage(AIProviderSettings.openAIFastModelKey) private var openAIFastModel = AIProviderSettings.defaultOpenAIFastModel
    @AppStorage(AIProviderSettings.openAISmartModelKey) private var openAISmartModel = AIProviderSettings.defaultOpenAISmartModel
    @AppStorage(AIProviderSettings.anthropicFastModelKey) private var anthropicFastModel = AIProviderSettings.defaultAnthropicFastModel
    @AppStorage(AIProviderSettings.anthropicSmartModelKey) private var anthropicSmartModel = AIProviderSettings.defaultAnthropicSmartModel
    @AppStorage(AIProviderSettings.museSparkModelKey) private var museSparkModel = AIProviderSettings.defaultMuseSparkModel
    @AppStorage(AIProviderSettings.openAICompatibleBaseURLKey) private var compatibleBaseURL = AIProviderSettings.defaultOpenAICompatibleBaseURL
    @AppStorage(AIProviderSettings.openAICompatibleFastModelKey) private var compatibleFastModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleSmartModelKey) private var compatibleSmartModel = AIProviderSettings.defaultOpenAICompatibleModel

    @State private var azureStatus: [AzureAssistantModel: String] = [:]
    @State private var azureInProgress: Set<AzureAssistantModel> = []

    var body: some View {
        SettingsHubPage(title: "Assistant") {
            SettingsHubModule("Provider") {
                SettingsHubPickerRow(icon: .assistant, title: "Provider", selection: $providerRawValue, identifier: "settings.assistant-provider") {
                    ForEach(AssistantProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                SettingsHubKeyStatusRow(credential: .init(assistant: provider))
            }

            SettingsHubModule("Model", footer: provider == .azureOpenAI ? nil : Text(modelFooter), iconRows: false) {
                if provider != .azureOpenAI && provider != .museSpark {
                    SettingsHubStack {
                        Text("Default model")
                            .font(.footnote)
                            .foregroundStyle(SettingsHubColor.secondaryText)
                            .accessibilityHidden(true)
                        Picker("Default model", selection: $tierRawValue) {
                            ForEach(ChatModelPreference.allCases) { preference in
                                Text(preference.displayName).tag(preference.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                }
                switch provider {
                case .gemini:
                    EmptyView()
                case .openRouter:
                    SettingsHubFieldRow(title: "Lite Assistant model", text: $openRouterLiteModel)
                    SettingsHubFieldRow(title: "Pro Assistant model", text: $openRouterProModel)
                    SettingsHubPickerRow(title: "OpenRouter route", selection: $routingRawValue) {
                        ForEach(OpenRouterRoutingMode.allCases) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                case .azureOpenAI:
                    SettingsHubFieldRow(title: "Resource endpoint", text: $azureEndpoint, placeholder: "https://resource.openai.azure.com", keyboard: .URL)
                    SettingsHubPickerRow(title: "Default model", selection: $azureDefaultModelRawValue) {
                        ForEach(AzureAssistantModel.allCases) { model in
                            Text(model.displayName).tag(model.rawValue)
                        }
                    }
                case .openAI:
                    SettingsHubFieldRow(title: "Fast model slug", text: $openAIFastModel)
                    SettingsHubFieldRow(title: "Smart model slug", text: $openAISmartModel)
                case .anthropic:
                    SettingsHubFieldRow(title: "Fast model slug", text: $anthropicFastModel)
                    SettingsHubFieldRow(title: "Smart model slug", text: $anthropicSmartModel)
                case .museSpark:
                    SettingsHubFieldRow(title: "Model slug", text: $museSparkModel)
                case .openAICompatible:
                    SettingsHubFieldRow(title: "Base URL (shared)", text: $compatibleBaseURL, placeholder: "https://api.meta.ai/v1", keyboard: .URL)
                    SettingsHubFieldRow(title: "Fast model slug", text: $compatibleFastModel)
                    SettingsHubFieldRow(title: "Smart model slug", text: $compatibleSmartModel)
                }
            }

            if provider == .azureOpenAI {
                azureDeployment(.sol, slug: $azureSmartModel, deployment: $azureSolDeployment)
                azureDeployment(.terra, slug: $azureFastModel, deployment: $azureTerraDeployment, footer: modelFooter)
            }

            SettingsHubModule("Conversation", footer: "Older turns are summarized before the conversation reaches this limit.") {
                SettingsHubPickerRow(icon: .settings, title: "Context", selection: $contextRawValue, identifier: "settings.context-budget") {
                    ForEach(ChatContextBudget.allCases) { budget in
                        Text(budget.displayName).tag(budget.rawValue)
                    }
                }
            }
        }
        .onAppear {
            if providerRawValue.isEmpty { providerRawValue = AssistantProvider.stored().rawValue }
        }
    }

    private var provider: AssistantProvider {
        AssistantProvider(rawValue: providerRawValue) ?? AssistantProvider.stored()
    }

    private var modelFooter: String {
        switch provider {
        case .gemini, .openRouter:
            "Fast uses the lightweight model; Smart uses the deeper model. Context is compacted before reaching the selected limit."
        case .azureOpenAI:
            "For each tier, enter the base model slug and your Azure deployment name. The slug is used for model limits and pricing; the deployment routes requests through Responses. API keys stay in Keychain."
        case .openAI:
            "Uses the Responses API with stateless, portable conversation replay. Model slugs stay editable and capabilities refresh from the runtime catalog."
        case .anthropic:
            "Uses the Messages API. Signed thinking blocks and tool IDs are preserved for later turns; model slugs stay editable."
        case .museSpark:
            "Uses Meta's OpenAI-compatible Model API. The model slug is editable, so app updates aren't required when models change."
        case .openAICompatible:
            "Uses the Chat Completions API at the base URL above. For an Azure resource, choose Azure OpenAI instead."
        }
    }

    private func azureDeployment(
        _ model: AzureAssistantModel,
        slug: Binding<String>,
        deployment: Binding<String>,
        footer: String? = nil
    ) -> some View {
        SettingsHubModule("\(model.displayName) deployment", footer: footer.map { Text($0) }, iconRows: false) {
            SettingsHubFieldRow(title: "\(model.displayName) base model slug", text: slug, identifier: "settings.azure-model.\(model.rawValue)")
            SettingsHubFieldRow(title: "\(model.displayName) deployment name", text: deployment, placeholder: "deployment-name")
            SettingsHubTestRow(
                title: "Test \(model.displayName)",
                inProgress: azureInProgress.contains(model),
                status: azureStatus[model],
                buttonIdentifier: "settings.azure-test.\(model.rawValue)",
                statusIdentifier: "settings.azure-status.\(model.rawValue)"
            ) {
                testAzure(model, deployment: deployment.wrappedValue)
            }
        }
    }

    private func testAzure(_ model: AzureAssistantModel, deployment: String) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OFJ_UI_TEST_MODE"] == "1" {
            azureStatus[model] = "Connected"
            return
        }
        #endif
        let trimmedDeployment = deployment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedDeployment.isEmpty else {
            azureStatus[model] = "Enter a deployment name"
            return
        }
        let endpoint: URL
        do {
            endpoint = try AzureOpenAIEndpoint.normalizedBaseURL(from: azureEndpoint)
        } catch {
            azureStatus[model] = AzureConnectionStatus.failureMessage(for: error)
            return
        }
        azureInProgress.insert(model)
        azureStatus[model] = nil
        Task {
            defer { azureInProgress.remove(model) }
            do {
                try AzureOpenAIEndpoint.validatePublicDestination(endpoint)
                guard let apiKey = KeychainService.azureOpenAIAPIKey, !apiKey.isEmpty else {
                    azureStatus[model] = "Save an API key first"
                    return
                }
                let descriptor = ChatModelCatalog.azureDescriptor(
                    baseModelID: AIProviderSettings.azureBaseModelID(for: model),
                    deployment: trimmedDeployment
                )
                let proxy = AzureOpenAIChatModelProxy(
                    configuration: ChatProxyConfiguration(descriptor: descriptor, apiKey: apiKey, endpoint: endpoint)
                )
                let turn = try await proxy.streamTurn(
                    request: ChatModelRequest(
                        systemPrompt: "This is a connection test. Reply with OK.",
                        messages: [ChatModelMessage(role: .user, parts: [.text("OK")])],
                        tools: []
                    ),
                    onTextUpdate: { _ in }
                )
                azureStatus[model] = turn.text.isEmpty ? "Reachable" : "Connected"
            } catch is CancellationError {
                azureStatus[model] = "Cancelled"
            } catch {
                azureStatus[model] = AzureConnectionStatus.failureMessage(for: error)
            }
        }
    }
}

// MARK: - Web Research

struct SettingsHubResearchPage: View {
    @AppStorage(AIProviderSettings.assistantResearchProviderKey) private var providerRawValue = AssistantResearchProvider.modelProvider.rawValue
    @AppStorage(AIProviderSettings.tavilySearchDepthKey) private var tavilyDepthRawValue = TavilySearchDepth.fast.rawValue
    @AppStorage(AIProviderSettings.parallelSearchModeKey) private var parallelModeRawValue = ParallelSearchMode.basic.rawValue

    @State private var status: String?
    @State private var inProgress = false

    var body: some View {
        SettingsHubPage(title: "Web Research") {
            SettingsHubModule("Provider", footer: providerFooter) {
                SettingsHubPickerRow(icon: .research, title: "Research provider", selection: $providerRawValue, identifier: "settings.research-provider") {
                    ForEach(AssistantResearchProvider.allCases) { provider in
                        Text(provider.displayName).tag(provider.rawValue)
                    }
                }
                if let credential = SettingsHubCredential(research: provider) {
                    SettingsHubKeyStatusRow(credential: credential)
                }
            }
            switch provider {
            case .modelProvider:
                EmptyView()
            case .tavily:
                SettingsHubModule("Search", footer: tavilyDepth.description, iconRows: false) {
                    SettingsHubPickerRow(title: "Search depth", selection: $tavilyDepthRawValue) {
                        ForEach(TavilySearchDepth.allCases) { depth in
                            Text(depth.displayName).tag(depth.rawValue)
                        }
                    }
                    SettingsHubTestRow(title: "Test connection", inProgress: inProgress, status: status, buttonIdentifier: "settings.tavily-test", action: testTavily)
                }
            case .parallel:
                SettingsHubModule("Search", footer: parallelMode.description, iconRows: false) {
                    SettingsHubPickerRow(title: "Search mode", selection: $parallelModeRawValue) {
                        ForEach(ParallelSearchMode.allCases) { mode in
                            Text(mode.displayName).tag(mode.rawValue)
                        }
                    }
                    SettingsHubTestRow(title: "Test search", inProgress: inProgress, status: status, note: "Test Search uses one low-cost Turbo request.", buttonIdentifier: "settings.parallel-test", action: testParallel)
                }
            case .exa:
                SettingsHubModule("Search", iconRows: false) {
                    SettingsHubTestRow(title: "Test search", inProgress: inProgress, status: status, note: "Test Search makes one small Exa request.", action: testExa)
                }
            }
        }
        .onChange(of: providerRawValue) { status = nil }
    }

    private var provider: AssistantResearchProvider { AssistantResearchProvider(rawValue: providerRawValue) ?? .modelProvider }
    private var tavilyDepth: TavilySearchDepth { TavilySearchDepth(rawValue: tavilyDepthRawValue) ?? .fast }
    private var parallelMode: ParallelSearchMode { ParallelSearchMode(rawValue: parallelModeRawValue) ?? .basic }

    private var providerFooter: String {
        switch provider {
        case .modelProvider:
            "Uses the selected Assistant model's native web-search capability."
        case .tavily:
            "Tavily searches independently of the Assistant model. Results and source links are saved with the conversation; API keys stay in Keychain and are never exported. Page downloads still use the app's protected URL fetcher."
        case .parallel:
            "Parallel returns objective-focused excerpts from multiple keyword queries. Results and source links are saved with the conversation; API keys stay in Keychain and are never exported. Page downloads still use the app's protected URL fetcher."
        case .exa:
            "Exa returns source text and citations to the same durable research pipeline. The API key stays in Keychain, and page downloads still use the app's protected URL fetcher."
        }
    }

    /// Returns the key when a test should run; otherwise records why not.
    private func preflight(_ key: String?) -> String? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["OFJ_UI_TEST_MODE"] == "1" {
            status = "Connected"
            return nil
        }
        #endif
        guard let key, !key.isEmpty else {
            status = "Save an API key first"
            return nil
        }
        inProgress = true
        status = nil
        return key
    }

    private func report(_ operation: () async throws -> Void) async {
        defer { inProgress = false }
        do {
            try await operation()
            status = "Connected"
        } catch is CancellationError {
            status = "Cancelled"
        } catch {
            status = error.localizedDescription
        }
    }

    private func testTavily() {
        guard let key = preflight(KeychainService.tavilyAPIKey) else { return }
        let depth = tavilyDepth
        Task {
            await report {
                try await TavilyChatWebSearchProvider(apiKey: key, depth: depth).testConnection()
            }
        }
    }

    private func testParallel() {
        guard let key = preflight(KeychainService.parallelAPIKey) else { return }
        Task {
            await report {
                try await ParallelChatWebSearchProvider(apiKey: key, mode: .turbo).testSearch()
            }
        }
    }

    private func testExa() {
        guard let key = preflight(KeychainService.exaAPIKey) else { return }
        Task {
            await report {
                try await ExaChatWebSearchProvider(apiKey: key).testSearch()
            }
        }
    }
}

// MARK: - API Keys

struct SettingsHubKeysPage: View {
    @Environment(SettingsHubCredentialStatus.self) private var credentials
    private var choices = SettingsHubAIChoices()

    var body: some View {
        let usage = choices.usage
        SettingsHubPage(title: "API Keys") {
            SettingsHubModule("Models") {
                ForEach(SettingsHubCredential.modelCredentials) { credential in
                    row(credential, usage: usage)
                }
            }
            SettingsHubModule(
                "Web research",
                footer: "Keys are stored in the iOS Keychain on this device. They are never included in backups, CSV exports, Turso mirrors, or diagnostics."
            ) {
                ForEach(SettingsHubCredential.researchCredentials) { credential in
                    row(credential, usage: usage)
                }
            }
        }
    }

    private func row(_ credential: SettingsHubCredential, usage: SettingsHubAIUsage) -> some View {
        let features = usage.features(using: credential)
        let saved = credentials.isSaved(credential)
        return SettingsHubNavigationRow(
            icon: .key,
            title: credential.displayName,
            subtitle: features.isEmpty ? nil : "In use by \(features.joined(separator: ", "))",
            route: .key(credential),
            identifier: "settings.hub.keys.\(credential.rawValue)"
        ) {
            HStack(spacing: 6) {
                SettingsHubStatusDot(style: saved ? .on : .off)
                SettingsHubValue(saved ? "Saved" : "Not set")
            }
        }
    }
}

struct SettingsHubKeyPage: View {
    let credential: SettingsHubCredential

    @Environment(SettingsHubCredentialStatus.self) private var credentials
    @Environment(ScanService.self) private var scanService
    @State private var input = ""
    @State private var confirmRemove = false
    @State private var saveFailed = false
    @FocusState private var fieldFocused: Bool
    private var choices = SettingsHubAIChoices()

    init(credential: SettingsHubCredential) {
        self.credential = credential
    }

    var body: some View {
        let saved = credentials.isSaved(credential)
        let features = choices.usage.features(using: credential)
        SettingsHubPage(title: "\(credential.displayName) Key") {
            SettingsHubModule(
                footer: features.isEmpty
                    ? "Not used by any feature with your current provider choices."
                    : "Currently used by \(features.joined(separator: ", "))."
            ) {
                SettingsHubValueRow(icon: .key, title: "Status") {
                    HStack(spacing: 6) {
                        SettingsHubStatusDot(style: saved ? .on : .warning)
                        SettingsHubValue(saved ? "Saved in Keychain" : "Not set")
                    }
                }
                SettingsHubStack {
                    Text(saved ? "Replace key" : "API key")
                        .font(.footnote)
                        .foregroundStyle(SettingsHubColor.secondaryText)
                        .accessibilityHidden(true)
                    SecureField(saved ? "Replace key" : "API key", text: $input, prompt: Text(credential.placeholder))
                        .font(.system(.subheadline, design: .monospaced))
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($fieldFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .settingsHubFieldStyle()
                        .accessibilityIdentifier("settings.hub.key-input")
                    HStack(spacing: 8) {
                        Button("Save", action: save)
                            .buttonStyle(SettingsHubPillButtonStyle(kind: .primary))
                            .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .accessibilityIdentifier("settings.hub.key-save")
                        if saved {
                            Button("Remove") { confirmRemove = true }
                                .buttonStyle(SettingsHubPillButtonStyle(kind: .danger))
                        }
                    }
                }
            }
            SettingsHubModule(footer: "Keys stay in the iOS Keychain on this device and are never exported.") {
                SettingsHubLinkRow(icon: .export, title: credential.managementTitle, destination: credential.managementURL)
            }
        }
        .confirmationDialog("Remove \(credential.displayName) key?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove Key", role: .destructive) {
                credentials.remove(credential)
                input = ""
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Features using this provider will stop working until a new key is saved.")
        }
        .alert("Couldn't Save Key", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The key couldn't be saved to Keychain. Try again.")
        }
    }

    private func save() {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        guard credentials.save(input, for: credential) else {
            saveFailed = true
            return
        }
        input = ""
        fieldFocused = false
        // Same follow-up as production Settings: a newly available image key
        // resumes Food Bank image generation that was waiting for it.
        let usage = choices.usage
        if usage.iconGenerationEnabled && usage.usesGeneratedImages && usage.iconCredential == credential {
            scanService.resumeQueuedFoodIconImageGeneration()
        }
    }
}
