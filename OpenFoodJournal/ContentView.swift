// Macros — Food Journaling App
// AGPL-3.0 License

import SwiftUI
import SwiftData

/// Root destinations that deserve persistent tab-bar placement.
/// Settings is intentionally a Journal destination instead of a fifth tab.
enum AppTab: String, CaseIterable, Hashable {
    case journal
    case foodBank
    case history
    case assistant
}

struct ContentView: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var userGoals
    @Environment(ChatService.self) private var chatService
    @Environment(AppNavigationRouter.self) private var navigation

    // Tracks the last version the user saw What's New for.
    // When the app version changes, the sheet is shown again.
    @AppStorage("lastSeenVersion") private var lastSeenVersion: String = ""
    @State private var usesColumnHistory = false
    @State private var showWhatsNew = false
    @State private var selectedTab: AppTab = Self.initialTab

    private static var initialTab: AppTab {
        #if DEBUG
        ScreenshotConfiguration.launchTab(in: ProcessInfo.processInfo.environment) ?? .journal
        #else
        .journal
        #endif
    }

    /// The current app version from Info.plist (e.g. "1.1")
    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Journal", image: "JournalTab", value: .journal) {
                DailyLogView()
            }
            Tab(foodCollectionName.title, image: "FoodBankTab", value: .foodBank) {
                FoodBankView()
            }
            Tab("History", image: "HistoryTab", value: .history) {
                HistoryView()
            }
            Tab("Assistant", image: "AssistantTab", value: .assistant) {
                ChatView(isSelected: selectedTab == .assistant, usesColumnHistory: usesColumnHistory)
            }
            .badge(chatService.isStreaming ? Text("Active") : nil)
        }
        // iPad: the four roots read as a top tab bar that can expand into a
        // sidebar. iPhone keeps its bottom tab bar; nothing moves into a fifth root.
        .tabViewStyle(.sidebarAdaptable)
        .background {
            // Measure the full tab window before system navigation reserves a rail or the keyboard moves.
            Color.clear
                .onGeometryChange(for: Bool.self) { proxy in
                    OFJTabletMetrics.usesColumnHistory(in: proxy.size)
                } action: { usesColumnHistory = $0 }
                .ignoresSafeArea()
        }
        .onChange(of: navigation.pendingAssistantHandoff, initial: true) { _, handoff in
            if handoff != nil {
                showWhatsNew = false
                selectedTab = .assistant
            }
        }
        // Scan photos switch tabs the same way, but only stage into the
        // composer — ChatView never auto-sends them.
        .onChange(of: navigation.pendingAssistantPhotoHandoff?.id, initial: true) { _, handoffID in
            if handoffID != nil {
                showWhatsNew = false
                selectedTab = .assistant
            }
        }
        .tabBarMinimizeBehavior(.never)
        .ofjScrollEdges()
        .safeAreaInset(edge: .top, spacing: 0) {
            if chatService.isStreaming && selectedTab != .assistant {
                globalAssistantBanner
                    .padding(.horizontal, OFJSpace.s12)
                    .padding(.top, OFJSpace.s6)
            }
        }
        .onAppear {
            // Show What's New sheet if the user hasn't seen this version yet
            if lastSeenVersion != currentVersion && selectedTab != .assistant && navigation.pendingAssistantHandoff == nil
                && navigation.pendingAssistantPhotoHandoff == nil {
                showWhatsNew = true
            }
        }
        #if DEBUG
        .task {
            // OFJ Dev only: `-ofj-fixture-scan-handoff food|label` stages a
            // generated two-photo handoff so the composer flow can be
            // exercised without a camera or real meals.
            if let source = AssistantScanHandoffFixture.requestedSource() {
                navigation.openAssistant(withPhotos: AssistantScanHandoffFixture.handoff(source: source))
            }
            // `-ofj-composer-demo` (UI-test mode only) opens the Assistant
            // for composer recordings.
            if AssistantComposerDemo.isActive || AssistantPhotoStorageFixture.isRequested {
                showWhatsNew = false
                selectedTab = .assistant
            }
        }
        #endif
        #if DEBUG
        .modifier(OFJNarrowWindowHarnessModifier())
        #endif
        .sheet(isPresented: $showWhatsNew, onDismiss: {
            // Mark this version as seen so the sheet isn't shown again
            lastSeenVersion = currentVersion
        }) {
            WhatsNewSheet()
        }
    }

    private var globalAssistantBanner: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let elapsed = max(0, Int(timeline.date.timeIntervalSince(chatService.activeStartedAt ?? timeline.date)))
            HStack(spacing: OFJSpace.s9) {
                ProgressView().controlSize(.small)
                VStack(alignment: .leading, spacing: OFJSpace.s1) {
                    Text(globalAssistantStatus)
                        .font(.caption.weight(.semibold))
                    Text(String(format: "%d:%02d", elapsed / 60, elapsed % 60))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { selectedTab = .assistant }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Open active Assistant conversation")
                Button {
                    chatService.cancelCurrentRun()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Stop Assistant")
            }
            .padding(.horizontal, OFJSpace.s12)
            .padding(.vertical, OFJSpace.s9)
            .glassEffect(
                .regular.tint(OFJColor.assistantActivity.opacity(0.10)),
                in: .rect(cornerRadius: OFJRadius.compactCard)
            )
            .accessibilityIdentifier("assistant.global-banner")
        }
    }

    private var globalAssistantStatus: String {
        switch chatService.activePhase ?? .queued {
        case .queued, .preparing: "Assistant · Preparing…"
        case .waitingForProvider: "Assistant · Waiting for \(chatService.activeProviderName ?? "provider")…"
        case .executingTools: "Assistant · Running tools…"
        case .awaitingApproval: "Assistant · Approval needed"
        case .finalizing: "Assistant · Finalizing…"
        case .suspended: "Assistant · Suspended"
        case .completed: "Assistant · Completed"
        case .failed: "Assistant · Failed"
        case .cancelled: "Assistant · Cancelled"
        }
    }
}

#Preview {
    let container = ModelContainer.preview
    let store = NutritionStore(modelContext: container.mainContext)
    let goals = UserGoals()
    let health = HealthKitService()
    ContentView()
        .ofjToastHost(accentTheme: .defaultTheme)
        .environment(AppNavigationRouter())
        .modelContainer(container)
        .environment(store)
        .environment(ScanService())
        .environment(health)
        .environment(goals)
        .environment(MealTimeSettings())
        .environment(AssistantSavedPromptStore())
        .environment(ChatService(
            modelContext: container.mainContext,
            nutritionStore: store,
            userGoals: goals,
            healthKitService: health
        ))
}
