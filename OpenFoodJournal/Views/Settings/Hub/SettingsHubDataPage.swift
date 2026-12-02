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

    @State private var showNoDataAlert = false
    @State private var showNoLogsAlert = false
    @State private var showImporter = false
    @State private var pendingBackup: OpenFoodJournalBackup?
    @State private var importSummary: BackupImportSummary?
    @State private var errorMessage: String?
    @State private var confirmClearDiagnostics = false
    @State private var exportFile: SettingsHubExportFile?

    var body: some View {
        SettingsHubPage(title: "Data & Backup") {
            SettingsHubICloudModule()
            SettingsHubModule("Export") {
                SettingsHubActionRow(icon: .export, title: "Export spreadsheet (CSV)", subtitle: "For analysis. Not a restorable backup.", tone: .standard, action: exportCSV)
                SettingsHubActionRow(icon: .data, title: "Export backup", subtitle: "Restorable JSON backup of your journal and saved foods.", tone: .standard, action: exportBackup)
            }
            // The system Save panel handles iPhone and iPad presentation. It
            // sits on its own view, apart from the page's backup importer.
            .fileExporter(
                isPresented: Binding(get: { exportFile != nil }, set: { if !$0 { exportFile = nil } }),
                document: exportFile,
                contentType: exportFile?.contentType ?? .json,
                defaultFilename: exportFile?.filename
            ) { result in
                if case .failure(let error) = result {
                    errorMessage = error.localizedDescription
                }
            }
            SettingsHubModule("Restore", footer: "Importing the same backup again updates existing data instead of duplicating it. API keys are never part of a backup.") {
                SettingsHubActionRow(icon: .import, title: "Import backup…", tone: .standard) {
                    showImporter = true
                }
            }
            SettingsHubModule("AI diagnostics", footer: "When enabled, AI diagnostics go to your Turso database. Unsent events are held briefly on this device.") {
                SettingsHubNavigationRow(icon: .cloud, title: "Delivery", value: diagnosticsDelivery, route: .turso)
                SettingsHubActionRow(icon: .export, title: "Export AI logs", tone: .standard, action: exportAILogs)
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
        .alert("Nothing to export", isPresented: $showNoDataAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Log some food first, then export your data.")
        }
        .alert("No AI logs", isPresented: $showNoLogsAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Enable Turso diagnostics, then use AI Scan or the Assistant. The export contains the last 14 days stored in your Turso database.")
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

    private func exportCSV() {
        let csv = nutritionStore.exportCSV()
        guard !csv.isEmpty else {
            showNoDataAlert = true
            return
        }
        exportFile = SettingsHubExportFile(
            data: Data(csv.utf8),
            contentType: .commaSeparatedText,
            filename: "OpenFoodJournal-Spreadsheet.csv"
        )
    }

    private func exportBackup() {
        do {
            let data = try nutritionStore.exportBackup(goals: goals, appSettings: backupSettings.record(mealTimes: mealTimeSettings))
            exportFile = SettingsHubExportFile(
                data: data,
                contentType: .json,
                filename: "OpenFoodJournal-Backup.json"
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func exportAILogs() {
        Task {
            guard let csv = try? await tursoMirror.exportDiagnosticCSV(), !csv.isEmpty else {
                showNoLogsAlert = true
                return
            }
            exportFile = SettingsHubExportFile(
                data: Data(csv.utf8),
                contentType: .commaSeparatedText,
                filename: "OpenFoodJournal-AI-Logs.csv"
            )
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

/// A generated export handed to the system Save panel through
/// `fileExporter`. The bytes are produced before the panel opens, so errors
/// and empty exports are still reported on the Settings page.
nonisolated struct SettingsHubExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]

    let data: Data
    let contentType: UTType
    let filename: String

    init(data: Data, contentType: UTType, filename: String) {
        self.data = data
        self.contentType = contentType
        self.filename = filename
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.init(data: data, contentType: configuration.contentType, filename: configuration.file.filename ?? "")
    }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
