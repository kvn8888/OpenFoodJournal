// OpenFoodJournal — Modular Hub Settings: Data & Backup
// AGPL-3.0 License
//
// CSV export, restore-grade JSON backup/import, AI log export and diagnostic
// clearing, with the same confirmations and copy as production Settings.

import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// The app settings carried in a JSON backup. Keys and defaults must match
/// the `@AppStorage` declarations elsewhere in the app so a backup restores
/// exactly what each screen reads.
struct SettingsHubBackupSettings: DynamicProperty {
    @AppStorage(OFJAccentTheme.storageKey) var accentTheme = OFJAccentTheme.defaultTheme.rawValue
    @AppStorage(AIProviderSettings.providerKey) var aiProvider = AIProviderSettings.defaultProvider.rawValue
    @AppStorage(AIProviderSettings.assistantProviderKey) var assistantProvider = ""
    @AppStorage(AIProviderSettings.assistantResearchProviderKey) var assistantResearchProvider = AssistantResearchProvider.modelProvider.rawValue
    @AppStorage(AIProviderSettings.tavilySearchDepthKey) var tavilySearchDepth = TavilySearchDepth.fast.rawValue
    @AppStorage(AIProviderSettings.parallelSearchModeKey) var parallelSearchMode = ParallelSearchMode.basic.rawValue
    @AppStorage("scan.useProModel") var useProModel = false
    @AppStorage(AIProviderSettings.openRouterLiteModelKey) var openRouterLiteModel = AIProviderSettings.defaultOpenRouterLiteModel
    @AppStorage(AIProviderSettings.openRouterProModelKey) var openRouterProModel = AIProviderSettings.defaultOpenRouterProModel
    @AppStorage(AIProviderSettings.openRouterEmojiModelKey) var openRouterEmojiModel = AIProviderSettings.defaultOpenRouterEmojiModel
    @AppStorage(AIProviderSettings.openRouterRoutingModeKey) var openRouterRoutingMode = OpenRouterRoutingMode.automatic.rawValue
    @AppStorage(AIProviderSettings.azureEndpointKey) var azureEndpoint = ""
    @AppStorage(AIProviderSettings.azureSolDeploymentKey) var azureSolDeployment = ""
    @AppStorage(AIProviderSettings.azureTerraDeploymentKey) var azureTerraDeployment = ""
    @AppStorage(AIProviderSettings.azureDefaultModelKey) var azureDefaultModel = AIProviderSettings.defaultAzureModel.rawValue
    @AppStorage(AIProviderSettings.azureSmartModelKey) var azureSmartModel = AzureAssistantModel.sol.rawValue
    @AppStorage(AIProviderSettings.azureFastModelKey) var azureFastModel = AzureAssistantModel.terra.rawValue
    @AppStorage(AIProviderSettings.openAIFastModelKey) var openAIFastModel = AIProviderSettings.defaultOpenAIFastModel
    @AppStorage(AIProviderSettings.openAISmartModelKey) var openAISmartModel = AIProviderSettings.defaultOpenAISmartModel
    @AppStorage(AIProviderSettings.anthropicFastModelKey) var anthropicFastModel = AIProviderSettings.defaultAnthropicFastModel
    @AppStorage(AIProviderSettings.anthropicSmartModelKey) var anthropicSmartModel = AIProviderSettings.defaultAnthropicSmartModel
    @AppStorage(AIProviderSettings.museSparkModelKey) var museSparkModel = AIProviderSettings.defaultMuseSparkModel
    @AppStorage(AIProviderSettings.openAICompatibleBaseURLKey) var openAICompatibleBaseURL = AIProviderSettings.defaultOpenAICompatibleBaseURL
    @AppStorage(AIProviderSettings.openAICompatibleLiteModelKey) var openAICompatibleLiteModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleProModelKey) var openAICompatibleProModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleEmojiModelKey) var openAICompatibleEmojiModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleFastModelKey) var openAICompatibleFastModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAICompatibleSmartModelKey) var openAICompatibleSmartModel = AIProviderSettings.defaultOpenAICompatibleModel
    @AppStorage(AIProviderSettings.openAIImageModelKey) var openAIImageModel = AIProviderSettings.defaultOpenAIImageModel
    @AppStorage(AIProviderSettings.openAICompatibleImageModelKey) var openAICompatibleImageModel = AIProviderSettings.defaultOpenAICompatibleImageModel
    @AppStorage(AIProviderSettings.foodIconImageProviderKey) var foodIconImageProvider = FoodIconImageProvider.gemini.rawValue
    @AppStorage(AIProviderSettings.chatContextBudgetKey) var chatContextBudget = ChatContextBudget.balanced.rawValue
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) var useGeneratedFoodIconImages = false
    @AppStorage(JournalPalette.storageKey) var journalPaletteData = Data()
    @AppStorage(JournalAppearanceSettings.showFoodImagesKey) var showJournalFoodImages = JournalAppearanceSettings.defaultShowFoodImages
    @AppStorage(PinnedMicronutrientSettings.idsKey) var pinnedMicronutrientIDsRaw = ""
    @AppStorage("off.contributeEnabled") var offContributeEnabled = false
    @AppStorage(AssistantCustomInstructions.enabledKey) var assistantCustomInstructionsEnabled = false
    @AppStorage(AssistantCustomInstructions.textKey) var assistantCustomInstructions = ""
    @Environment(AssistantSavedPromptStore.self) var savedPrompts

    func record(mealTimes: MealTimeSettings) -> AppSettingsRecord {
        AppSettingsRecord(
            accentTheme: accentTheme,
            aiProvider: aiProvider,
            assistantProvider: assistantProvider,
            assistantResearchProvider: assistantResearchProvider,
            tavilySearchDepth: tavilySearchDepth,
            parallelSearchMode: parallelSearchMode,
            useProModel: useProModel,
            openRouterLiteModel: openRouterLiteModel,
            openRouterProModel: openRouterProModel,
            openRouterEmojiModel: openRouterEmojiModel,
            openRouterRoutingMode: openRouterRoutingMode,
            azureEndpoint: azureEndpoint,
            azureSolDeployment: azureSolDeployment,
            azureTerraDeployment: azureTerraDeployment,
            azureDefaultModel: azureDefaultModel,
            azureSmartModel: azureSmartModel,
            azureFastModel: azureFastModel,
            openAIFastModel: openAIFastModel,
            openAISmartModel: openAISmartModel,
            anthropicFastModel: anthropicFastModel,
            anthropicSmartModel: anthropicSmartModel,
            museSparkModel: museSparkModel,
            openAICompatibleBaseURL: openAICompatibleBaseURL,
            openAICompatibleLiteModel: openAICompatibleLiteModel,
            openAICompatibleProModel: openAICompatibleProModel,
            openAICompatibleEmojiModel: openAICompatibleEmojiModel,
            openAICompatibleFastModel: openAICompatibleFastModel,
            openAICompatibleSmartModel: openAICompatibleSmartModel,
            openAIImageModel: openAIImageModel,
            openAICompatibleImageModel: openAICompatibleImageModel,
            foodIconImageProvider: foodIconImageProvider,
            chatContextBudget: chatContextBudget,
            useGeneratedFoodIconImages: useGeneratedFoodIconImages,
            showJournalFoodImages: showJournalFoodImages,
            journalPalette: JournalPalette.read(journalPaletteData),
            pinnedMicronutrientIDs: PinnedMicronutrientSettings.decode(pinnedMicronutrientIDsRaw),
            offContributeEnabled: offContributeEnabled,
            breakfastStartMinutes: mealTimes.breakfastStartMinutes,
            lunchStartMinutes: mealTimes.lunchStartMinutes,
            dinnerStartMinutes: mealTimes.dinnerStartMinutes,
            assistantSavedPrompts: savedPrompts.prompts,
            assistantStarterPromptsHidden: savedPrompts.startersHidden,
            assistantCustomInstructionsEnabled: assistantCustomInstructionsEnabled,
            assistantCustomInstructions: assistantCustomInstructions
        )
    }

    func apply(_ settings: AppSettingsRecord, mealTimes: MealTimeSettings) {
        accentTheme = OFJAccentTheme.resolved(from: settings.accentTheme).rawValue
        aiProvider = settings.aiProvider
        assistantProvider = settings.assistantProvider
        assistantResearchProvider = settings.assistantResearchProvider
        tavilySearchDepth = settings.tavilySearchDepth
        parallelSearchMode = settings.parallelSearchMode
        useProModel = settings.useProModel
        openRouterLiteModel = settings.openRouterLiteModel
        openRouterProModel = settings.openRouterProModel
        openRouterEmojiModel = settings.openRouterEmojiModel
        openRouterRoutingMode = settings.openRouterRoutingMode
        azureEndpoint = settings.azureEndpoint
        azureSolDeployment = settings.azureSolDeployment
        azureTerraDeployment = settings.azureTerraDeployment
        azureDefaultModel = settings.azureDefaultModel
        azureSmartModel = settings.azureSmartModel
        azureFastModel = settings.azureFastModel
        openAIFastModel = settings.openAIFastModel
        openAISmartModel = settings.openAISmartModel
        anthropicFastModel = settings.anthropicFastModel
        anthropicSmartModel = settings.anthropicSmartModel
        museSparkModel = settings.museSparkModel
        openAICompatibleBaseURL = settings.openAICompatibleBaseURL
        openAICompatibleLiteModel = settings.openAICompatibleLiteModel
        openAICompatibleProModel = settings.openAICompatibleProModel
        openAICompatibleEmojiModel = settings.openAICompatibleEmojiModel
        openAICompatibleFastModel = settings.openAICompatibleFastModel
        openAICompatibleSmartModel = settings.openAICompatibleSmartModel
        openAIImageModel = settings.openAIImageModel
        openAICompatibleImageModel = settings.openAICompatibleImageModel
        foodIconImageProvider = settings.foodIconImageProvider
        chatContextBudget = settings.chatContextBudget
        useGeneratedFoodIconImages = settings.useGeneratedFoodIconImages
        journalPaletteData = settings.journalPalette?.encoded ?? Data()
        showJournalFoodImages = settings.showJournalFoodImages
        pinnedMicronutrientIDsRaw = PinnedMicronutrientSettings.encode(settings.pinnedMicronutrientIDs)
        offContributeEnabled = settings.offContributeEnabled
        mealTimes.breakfastStartMinutes = settings.breakfastStartMinutes
        mealTimes.lunchStartMinutes = settings.lunchStartMinutes
        mealTimes.dinnerStartMinutes = settings.dinnerStartMinutes
        if let prompts = settings.assistantSavedPrompts {
            savedPrompts.replaceAll(with: prompts, startersHidden: settings.assistantStarterPromptsHidden ?? savedPrompts.startersHidden)
        }
        if let enabled = settings.assistantCustomInstructionsEnabled { assistantCustomInstructionsEnabled = enabled }
        if let text = settings.assistantCustomInstructions { assistantCustomInstructions = text }
    }
}

struct SettingsHubDataPage: View {
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var goals
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    @Environment(TursoMirrorService.self) private var tursoMirror
    private var backupSettings = SettingsHubBackupSettings()

    @State private var showImporter = false
    @State private var pendingBackup: OpenFoodJournalBackup?
    @State private var importSummary: BackupImportSummary?
    @State private var errorMessage: String?
    @State private var confirmClearDiagnostics = false

    var body: some View {
        SettingsHubPage(title: "Data & Backup") {
            SettingsHubICloudModule()
            SettingsHubModule("Export") {
                SettingsHubShareRow(icon: .export, title: "Export spreadsheet (CSV)", subtitle: "For analysis. Not a restorable backup.", item: spreadsheetExport, preview: SharePreview("Journal spreadsheet"))
                SettingsHubShareRow(icon: .data, title: "Export backup", subtitle: "Restorable JSON backup of your journal and saved foods.", item: backupExport, preview: SharePreview("OpenFoodJournal backup"))
            }
            SettingsHubModule("Restore", footer: "Importing the same backup again updates existing data instead of duplicating it. API keys are never part of a backup.") {
                SettingsHubActionRow(icon: .import, title: "Import backup…", tone: .standard) {
                    showImporter = true
                }
            }
            SettingsHubModule("AI diagnostics", footer: "When enabled, AI diagnostics go to your Turso database. Unsent events are held briefly on this device.") {
                SettingsHubNavigationRow(icon: .cloud, title: "Delivery", value: diagnosticsDelivery, route: .turso)
                SettingsHubShareRow(icon: .export, title: "Export AI logs", item: aiLogsExport, preview: SharePreview("AI logs"))
                SettingsHubActionRow(icon: .reset, title: "Clear AI diagnostics", tone: .danger) {
                    confirmClearDiagnostics = true
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
            handleImportSelection(result)
        }
        .confirmationDialog(
            "Import Backup?",
            isPresented: Binding(get: { pendingBackup != nil }, set: { if !$0 { pendingBackup = nil } }),
            titleVisibility: .visible,
            presenting: pendingBackup
        ) { backup in
            Button("Import Backup") { performImport(backup) }
            Button("Cancel", role: .cancel) { pendingBackup = nil }
        } message: { backup in
            Text("Importing the same backup again updates existing data instead of duplicating it.\n\n\(backup.importSummaryText)")
        }
        .confirmationDialog("Clear AI Diagnostics?", isPresented: $confirmClearDiagnostics, titleVisibility: .visible) {
            Button("Clear Diagnostics", role: .destructive) {
                Task { await tursoMirror.clearAIDiagnostics() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes AI logs and timing data from Turso and clears queued events. Your conversations, run results, and usage totals are kept.")
        }
        .alert("Backup Imported", isPresented: Binding(get: { importSummary != nil }, set: { if !$0 { importSummary = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importSummary?.message ?? "")
        }
        .alert("Backup Import Failed", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var diagnosticsDelivery: String {
        guard OFJBuildEnvironment.current != .debug else { return "Unavailable" }
        return tursoMirror.isEnabled && tursoMirror.includeDiagnostics ? "Turso · On" : "Off"
    }

    // Each export is built only when the user picks a share destination.

    private var spreadsheetExport: SettingsHubExport {
        SettingsHubExport(filename: "OpenFoodJournal-Spreadsheet.csv", contentType: .commaSeparatedText) { [store = nutritionStore] in
            let csv = store.exportCSV()
            guard !csv.isEmpty else { throw SettingsHubExportError.noJournalData }
            return Data(csv.utf8)
        }
    }

    private var backupExport: SettingsHubExport {
        SettingsHubExport(filename: "OpenFoodJournal-Backup.json", contentType: .json) {
            [store = nutritionStore, goals = goals, mealTimes = mealTimeSettings, settings = backupSettings] in
            try store.exportBackup(goals: goals, appSettings: settings.record(mealTimes: mealTimes))
        }
    }

    private var aiLogsExport: SettingsHubExport {
        SettingsHubExport(filename: "OpenFoodJournal-AI-Logs.csv", contentType: .commaSeparatedText) { [mirror = tursoMirror] in
            guard let csv = try? await mirror.exportDiagnosticCSV(), !csv.isEmpty else {
                throw SettingsHubExportError.noAILogs
            }
            return Data(csv.utf8)
        }
    }

    private func handleImportSelection(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            pendingBackup = try OpenFoodJournalBackup.decoded(from: Data(contentsOf: url))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func performImport(_ backup: OpenFoodJournalBackup) {
        defer { pendingBackup = nil }
        do {
            let summary = try nutritionStore.importBackup(backup, goals: goals)
            backupSettings.apply(backup.appSettings, mealTimes: mealTimeSettings)
            importSummary = summary
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// A file for the system share sheet. `build` runs only when the user picks
/// a destination, so opening Data & Backup never serializes the journal.
nonisolated struct SettingsHubExport: Transferable {
    let filename: String
    let contentType: UTType
    let build: @MainActor @Sendable () async throws -> Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { try await $0.file() }
            .exportingCondition { $0.contentType == .json }
        FileRepresentation(exportedContentType: .commaSeparatedText) { try await $0.file() }
            .exportingCondition { $0.contentType == .commaSeparatedText }
    }

    private func file() async throws -> SentTransferredFile {
        let data = try await build()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return SentTransferredFile(url)
    }
}

/// Shown by the share sheet when an export has nothing to send.
nonisolated enum SettingsHubExportError: LocalizedError {
    case noJournalData
    case noAILogs

    var errorDescription: String? {
        switch self {
        case .noJournalData:
            "Log some food first, then export your data."
        case .noAILogs:
            "Enable Turso diagnostics, then use AI Scan or the Assistant. The export contains the last 14 days stored in your Turso database."
        }
    }
}
