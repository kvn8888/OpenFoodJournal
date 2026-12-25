// Macros — Food Journaling App
// AGPL-3.0 License

import AppIntents
import Combine
import Foundation
import SwiftData
import SwiftUI
import UIKit

@main
struct MacrosApp: App {
    private let modelContainer: ModelContainer
    private let runtimeModelCatalog: RuntimeModelCatalog
    private let isTestMode: Bool
    private let iCloudSyncStore: ICloudSyncStore
    #if PREVIEW
    private let previewICloudEventProbe: PreviewICloudEventProbe?
    #endif
    @State private var nutritionStore: NutritionStore
    @State private var scanService: ScanService
    @State private var tursoMirrorService: TursoMirrorService
    @State private var healthKitService: HealthKitService
    @State private var chatService: ChatService
    @State private var userGoals: UserGoals
    @State private var mealTimeSettings: MealTimeSettings
    @State private var navigation: AppNavigationRouter
    @State private var offService = OpenFoodFactsService()
    @State private var savedPrompts: AssistantSavedPromptStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(FoodCollectionName.usePantryKey) private var usePantry = FoodCollectionName.defaultUsePantry
    @AppStorage(JournalPalette.storageKey) private var journalPaletteData = Data()
    @AppStorage(OFJAccentTheme.storageKey) private var accentThemeRawValue =
        OFJAccentTheme.defaultTheme.rawValue

    /// CloudKit container for this build configuration.
    ///
    /// Debug, Preview, and Release name *different containers*, not the same
    /// container in different CloudKit environments. Environment routing is
    /// decided by code signing and is invisible in source; this is explicit and
    /// cannot drift. Must stay in sync with the
    /// `com.apple.developer.icloud-container-identifiers` entry in the matching
    /// entitlements file.
    // Internal so the Debug unit suite can enforce the runtime half of the
    // source-entitlements contract without launching CloudKit.
    static var cloudKitContainerIdentifier: String {
        OFJBuildEnvironment.current.cloudKitContainerIdentifier
    }

    init() {
        // Resolve once before onboarding can write a new, scan-only preference.
        AssistantProvider.initializeSelection()
        let environment = ProcessInfo.processInfo.environment
        let isUITest = environment["OFJ_UI_TEST_MODE"] == "1"
        let isTest = environment["XCTestConfigurationFilePath"] != nil || isUITest
        #if DEBUG
        ScreenshotConfiguration.prepare()
        if isUITest {
            let defaults = UserDefaults.standard
            defaults.set(true, forKey: "hasCompletedOnboarding")
            defaults.set(
                Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
                forKey: "lastSeenVersion"
            )
            let fixtureProvider: AssistantProvider =
                environment["OFJ_FIXTURE_ONBOARDING_OPTIONS"] == "1" ? .openAI : .gemini
            defaults.set(fixtureProvider.rawValue, forKey: AIProviderSettings.assistantProviderKey)
            defaults.set(ChatContextBudget.efficient.rawValue, forKey: AIProviderSettings.chatContextBudgetKey)
            defaults.set("https://uitest.openai.azure.com", forKey: AIProviderSettings.azureEndpointKey)
            defaults.set("ui-sol-deployment", forKey: AIProviderSettings.azureSolDeploymentKey)
            defaults.set("ui-terra-deployment", forKey: AIProviderSettings.azureTerraDeploymentKey)
            // Saved prompts and instructions live in UserDefaults, which
            // outlives each launch. Start clean unless a test checks persistence.
            if !ProcessInfo.processInfo.arguments.contains("-ofj-keep-assistant-prompts") {
                for key in [AssistantSavedPromptStore.promptsKey, AssistantSavedPromptStore.startersHiddenKey,
                            AssistantCustomInstructions.enabledKey, AssistantCustomInstructions.textKey, FoodIconInstructions.textKey] {
                    defaults.removeObject(forKey: key)
                }
            }
        }
        #endif
        let config: ModelConfiguration
        var selectedSyncStore: ICloudSyncStore = .localOnly
        if isTest {
            // Tests use in-memory store without CloudKit
            config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        } else {
            // Sync via CloudKit private database. Debug builds ship a separate
            // entitlements file naming a different container, so a developer
            // build can never read or write the production dataset. This is
            // declared here rather than inferred from the signing environment.
            config = ModelConfiguration(
                cloudKitDatabase: .private(Self.cloudKitContainerIdentifier)
            )
            selectedSyncStore = .privateCloud(Self.cloudKitContainerIdentifier)
        }
        #if PREVIEW
        let eventProbe = PreviewICloudEventProbe(configuration: config, store: selectedSyncStore)
        #endif
        let container: ModelContainer
        do {
            container = try ModelContainer(
                for: NutritionEntry.self, DailyLog.self, SavedFood.self, TrackedContainer.self, Preferences.self, GeminiScanLog.self, GeminiCostAccumulator.self, ChatThread.self, ChatMessage.self, ChatAttachment.self, AssistantPhotoDeletion.self, ChatContextCheckpoint.self, ChatSourceArtifact.self, ChatAgentRun.self, ChatWriteExecutionRecord.self, ChatDiagnosticSpan.self, ChatUsageDailyAggregate.self,
                configurations: config
            )
        } catch {
            #if DEBUG
            // A developer build whose CloudKit container is not provisioned yet
            // must not hard-crash at launch — that reads as a code bug. Fall
            // back to an in-memory store so the UI is still inspectable.
            print("[OFJ Dev] CloudKit ModelContainer unavailable, using in-memory store: \(error)")
            selectedSyncStore = .localOnly
            do {
                container = try ModelContainer(
                    for: NutritionEntry.self, DailyLog.self, SavedFood.self, TrackedContainer.self, Preferences.self, GeminiScanLog.self, GeminiCostAccumulator.self, ChatThread.self, ChatMessage.self, ChatAttachment.self, AssistantPhotoDeletion.self, ChatContextCheckpoint.self, ChatSourceArtifact.self, ChatAgentRun.self, ChatWriteExecutionRecord.self, ChatDiagnosticSpan.self, ChatUsageDailyAggregate.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
                )
            } catch {
                fatalError("Failed to create in-memory ModelContainer: \(error)")
            }
            #else
            fatalError("Failed to create ModelContainer: \(error)")
            #endif
        }
        modelContainer = container
        iCloudSyncStore = selectedSyncStore
        #if PREVIEW
        previewICloudEventProbe = eventProbe
        eventProbe?.attach(to: container)
        #endif
        let modelCatalog = RuntimeModelCatalog()
        runtimeModelCatalog = modelCatalog
        isTestMode = isTest
        let tursoMirror = TursoMirrorService(modelContext: container.mainContext)
        _tursoMirrorService = State(initialValue: tursoMirror)
        let health = HealthKitService(tursoMirror: tursoMirror)
        _healthKitService = State(initialValue: health)
        let store = NutritionStore(
            modelContext: container.mainContext,
            tursoMirror: tursoMirror,
            healthSyncer: health,
            isHealthSyncEnabled: {
                UserDefaults.standard.bool(forKey: "healthkit.enabled")
            }
        )
        _nutritionStore = State(initialValue: store)
        let mealTimeSettings = MealTimeSettings()
        _mealTimeSettings = State(initialValue: mealTimeSettings)
        let navigation = AppNavigationRouter()
        _navigation = State(initialValue: navigation)
        let foodLogging = SiriFoodLoggingService(
            modelContext: container.mainContext,
            nutritionStore: store,
            mealTimeSettings: mealTimeSettings,
            isProtectedDataAvailable: { !isTest && UIApplication.shared.isProtectedDataAvailable },
            assistantLookup: { request, quantity, unit in
                try await SiriAssistantNutritionLookup().lookup(request: request, quantity: quantity, unit: unit)
            }
        )
        let siriRuntime = SiriAppRuntime(foodLogging: foodLogging, navigation: navigation)
        AppDependencyManager.shared.add(dependency: siriRuntime)
        if !isTest { SiriAppRuntime.refreshShortcutParameters() }
        let scanService = ScanService(
            modelContext: container.mainContext,
            tursoMirror: tursoMirror,
            modelCatalog: isTest ? nil : modelCatalog
        )
        store.configureFoodImageGenerationQueue(scanService)
        _scanService = State(initialValue: scanService)
        let goals = UserGoals()
        _userGoals = State(initialValue: goals)
        _savedPrompts = State(initialValue: AssistantSavedPromptStore())
        #if DEBUG
        if isUITest {
            if !ScreenshotConfiguration.isEnabled, !AssistantPhotoStorageFixture.isRequested,
               AssistantComposerDemo.mode != .history {
                let thread = ChatThread(title: "Interrupted research")
                container.mainContext.insert(thread)
                let base = Date(timeIntervalSince1970: 1_700_200_000)
                for index in 0..<6 {
                    let message = ChatMessage(
                        role: index.isMultiple(of: 2) ? .user : .model,
                        text: "Saved turn \(index + 1)",
                        timestamp: base.addingTimeInterval(Double(index))
                    )
                    message.thread = thread
                    container.mainContext.insert(message)
                    let attachment = ChatAttachment(
                        data: Data(repeating: 0x20, count: 60_000),
                        mimeType: "application/pdf",
                        filename: "context-\(index + 1).pdf"
                    )
                    attachment.message = message
                    container.mainContext.insert(attachment)
                    message.attachments?.append(attachment)
                    thread.messages?.append(message)
                }
                let interrupted = ChatAgentRun(providerID: "gemini", modelID: "ui-test")
                interrupted.thread = thread
                container.mainContext.insert(interrupted)
                thread.agentRuns?.append(interrupted)
                try? container.mainContext.save()
            }

            _chatService = State(initialValue: ChatService(
                modelContext: container.mainContext,
                nutritionStore: store,
                userGoals: goals,
                healthKitService: health,
                tursoMirror: tursoMirror,
                modelProxyFactory: { selection in
                    AssistantUITestModelProxy(descriptor: selection.descriptor)
                },
                apiKeyProvider: { _ in environment["OFJ_UI_TEST_MISSING_KEY"] == "1" ? nil : "ui-test-key" },
                modelCatalog: nil
            ))
        } else {
            _chatService = State(initialValue: ChatService(
                modelContext: container.mainContext,
                nutritionStore: store,
                userGoals: goals,
                healthKitService: health,
                tursoMirror: tursoMirror,
                modelCatalog: modelCatalog
            ))
        }
        #else
        _chatService = State(initialValue: ChatService(
            modelContext: container.mainContext,
            nutritionStore: store,
            userGoals: goals,
            healthKitService: health,
            tursoMirror: tursoMirror,
            modelCatalog: modelCatalog
        ))
        #endif

        if !isTest && !container.configurations.contains(where: { $0.isStoredInMemoryOnly }) {
            let root = URL.cachesDirectory.appendingPathComponent("AssistantPhotos", isDirectory: true)
            #if DEBUG || PREVIEW
            let cloud = AssistantPhotoCloud(identifier: Self.cloudKitContainerIdentifier)
            _chatService.wrappedValue.memoryStore = AssistantMemory(
                root: URL.applicationSupportDirectory.appendingPathComponent("ReviewedPreferences"),
                owner: { try await cloud.owner() }
            )
            #endif
            _chatService.wrappedValue.photoStore = AssistantPhotoStore(
                context: container.mainContext, cache: AssistantPhotoCache(root: root),
                remote: AssistantPhotoCloud(identifier: Self.cloudKitContainerIdentifier),
                iconStagingDirectory: URL.applicationSupportDirectory.appendingPathComponent("PendingFoodIcons")
            )
        }

        #if DEBUG
        if ProcessInfo.processInfo.environment["OFJ_SCREENSHOT_MODE"] == "1",
           ProcessInfo.processInfo.environment["OFJ_MEMORY_FIXTURE"] == "1" {
            _chatService.wrappedValue.memoryStore = AssistantMemory(
                root: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                owner: { "fixture" }
            )
        }
        if AssistantPhotoStorageFixture.isRequested {
            let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let fixtureStore = AssistantPhotoStore(
                context: container.mainContext, cache: AssistantPhotoCache(root: root),
                remote: AssistantFixturePhotoRemote()
            )
            _chatService.wrappedValue.photoStore = fixtureStore
            if let thread = try? AssistantPhotoStorageFixture.seed(in: container.mainContext) {
                Task { await AssistantPhotoStorageFixture.verify(thread: thread, context: container.mainContext, store: fixtureStore) }
            }
        }
        #endif

        store.iconStore = _chatService.wrappedValue.photoStore
        scanService.iconStore = store.iconStore

        // Ensure the Preferences singleton exists in SwiftData
        _ = Preferences.current(in: container.mainContext)
        if !isTest {
            _chatService.wrappedValue.backgroundExecution = ChatBackgroundExecution()
        }
        _ = GeminiCostAccumulator.current(in: container.mainContext)
        let expiredAILogCount = GeminiScanLog.pruneExpired(in: container.mainContext)
        let expiredAssistantSpanCount = ChatDiagnosticSpan.pruneExpired(in: container.mainContext)
        if expiredAILogCount + expiredAssistantSpanCount > 0 {
            // These model types remain only as a compatibility shell while
            // older CloudKit-backed rows migrate to append-only Turso events.
            try? container.mainContext.save()
        }
        #if DEBUG
        if ScreenshotConfiguration.isEnabled {
            do {
                try ScreenshotFixtures.seed(in: container.mainContext)
            } catch {
                // Never silently produce an empty gallery when fixture setup fails.
                fatalError("Screenshot fixture setup failed: \(error)")
            }
        }
        #endif
    }

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("hasRetrolinkedMappings") private var hasRetrolinkedMappings = false

    private var accentTheme: OFJAccentTheme {
        OFJAccentTheme.resolved(from: accentThemeRawValue)
    }

    private var rootView: some View {
        Group {
            if hasCompletedOnboarding {
                ContentView()
                    .cursorAtEnd()
                    .tint(accentTheme.accentColor)
                    .environment(\.ofjAccentTheme, accentTheme)
                    .environment(\.journalPalette, JournalPalette.read(journalPaletteData))
                    .environment(\.foodCollectionName, FoodCollectionName(usePantry: usePantry))
                    .environment(\.iCloudSyncStore, iCloudSyncStore)
                    #if PREVIEW
                    .environment(\.previewICloudEventProbe, previewICloudEventProbe)
                    #endif
                    .modelContainer(modelContainer)
                    .environment(nutritionStore)
                    .environment(scanService)
                    .environment(chatService)
                    .environment(navigation)
                    .environment(tursoMirrorService)
                    .environment(healthKitService)
                    .environment(userGoals)
                    .environment(mealTimeSettings)
                    .environment(offService)
                    .environment(savedPrompts)
                    .task {
                        chatService.photoStore?.schedule()
                        // Keep entry/day relationships healthy after CloudKit sync or app updates.
                        nutritionStore.repairDailyLogEntryRelationships()
                        await reconcilePendingHealthKitEntries()

                        // One-time migration: link old entries to SavedFoods and dedup mappings
                        if !hasRetrolinkedMappings {
                            nutritionStore.deduplicateAllMappings()
                            nutritionStore.retrolinkOrphanedEntries()
                            hasRetrolinkedMappings = true
                        }
                        tursoMirrorService.scheduleMirror(reason: "app_launch")
                        await tursoMirrorService.migrateLegacyDiagnostics()
                        if !isTestMode {
                            _ = await runtimeModelCatalog.refreshIfNeeded()
                        }
                    }
                    // Recheck immediately on launch/foreground and while active
                    // so remote CloudKit arrivals and an open app also expire.
                    // SwiftUI cancels this single task when the scene is inactive.
                    .task(id: scenePhase) {
                        guard scenePhase == .active else { return }
                        while !Task.isCancelled {
                            nutritionStore.expireUnusedShelfFoods()
                            do {
                                try await Task.sleep(for: .seconds(60))
                            } catch {
                                return
                            }
                        }
                    }
                    .onReceive(foodBankSaveNotifications) { notification in
                        if !isTestMode && SiriAppRuntime.foodBankWasSaved(notification) {
                            SiriAppRuntime.refreshShortcutParameters()
                        }
                    }
                    .onChange(of: scenePhase) { _, phase in
                        if phase == .active {
                            chatService.photoStore?.schedule()
                            chatService.applicationDidBecomeActive()
                            tursoMirrorService.scheduleMirror(reason: "app_foreground")
                            Task {
                                await reconcilePendingHealthKitEntries()
                                await tursoMirrorService.migrateLegacyDiagnostics()
                                _ = await tursoMirrorService.flushDiagnosticOutbox()
                                if !isTestMode {
                                    _ = await runtimeModelCatalog.refreshIfNeeded()
                                }
                            }
                        } else if phase == .background {
                            chatService.applicationDidEnterBackground()
                        }
                    }
            } else {
                OnboardingView()
                    .tint(accentTheme.accentColor)
                    .environment(\.ofjAccentTheme, accentTheme)
                    .environment(\.journalPalette, JournalPalette.read(journalPaletteData))
                    .environment(\.foodCollectionName, FoodCollectionName(usePantry: usePantry))
                    .environment(\.iCloudSyncStore, iCloudSyncStore)
                    #if PREVIEW
                    .environment(\.previewICloudEventProbe, previewICloudEventProbe)
                    #endif
                    .modelContainer(modelContainer)
                    .environment(nutritionStore)
                    .environment(scanService)
                    .environment(chatService)
                    .environment(tursoMirrorService)
                    .environment(healthKitService)
                    .environment(userGoals)
                    .environment(mealTimeSettings)
                    .environment(offService)
                    .environment(savedPrompts)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            rootView.ofjToastHost(accentTheme: accentTheme)
        }
        .onChange(of: scenePhase) { _, phase in
            if !isTestMode && phase == .active {
                #if PREVIEW
                previewICloudEventProbe?.refreshAccount()
                #endif
                SiriAppRuntime.refreshShortcutParameters()
            }
        }
    }

    private var foodBankSaveNotifications: NotificationCenter.Publisher {
        NotificationCenter.default.publisher(for: ModelContext.didSave, object: modelContainer.mainContext)
    }

    /// HealthKit is a derived export target, so any mutation interrupted by
    /// backgrounding or an older app build must be reconciled from SwiftData.
    /// This also repairs Assistant-created entries that predate centralized
    /// mutation-side synchronization.
    private func reconcilePendingHealthKitEntries() async {
        guard UserDefaults.standard.bool(forKey: "healthkit.enabled") else { return }
        if !healthKitService.isAuthorized {
            await healthKitService.requestAuthorization()
        }
        guard healthKitService.isAuthorized else { return }

        let pending = nutritionStore.entriesNeedingHealthSync()
        guard !pending.isEmpty else { return }
        _ = await healthKitService.syncMissingEntries(
            pending,
            in: modelContainer.mainContext
        )
    }
}
