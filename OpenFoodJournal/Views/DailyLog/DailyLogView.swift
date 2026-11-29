// Macros — Food Journaling App
// AGPL-3.0 License

import SwiftUI
import SwiftData
import UIKit

enum JournalRoute: CaseIterable, Hashable {
    case settings
}

struct DailyLogView: View {
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(ScanService.self) private var scanService
    @Environment(UserGoals.self) private var goals
    @Environment(AppNavigationRouter.self) private var navigation

    @Query private var journalLogs: [DailyLog]

    @State private var selectedDate: Date = AppPresentationDate.now
    @State private var presentedSheet: DailyLogSheet?
    @State private var selectedEntry: NutritionEntry?
    // Captures the selected date when the user opens the scan camera,
    // so the result is logged to the correct day even if the calendar changes.
    @State private var scanDate: Date = AppPresentationDate.now
    /// iPad Design B: the selected entry and its unsaved serving, owned above
    /// the layout so pane ⇄ pushed page and rotation keep the same draft.
    @State private var servingDrafts = JournalServingDrafts()
    @State private var paneLayout: OFJPaneLayout = .phone

    init() {
        _journalLogs = Query(JournalDayData.fetchDescriptor(referenceDate: AppPresentationDate.now))
    }

    private var selectedMonthAndYear: String {
        selectedDate.formatted(.dateTime.month(.wide).year())
    }

    private var isShowingToday: Bool {
        Calendar.current.isDate(selectedDate, inSameDayAs: AppPresentationDate.now)
    }

    var body: some View {
        // Query observes collection membership (including a formerly empty
        // day). Reading each selected log's entry values here also observes
        // edits and relationship moves, including changes outside NutritionStore.
        // Derive once per render, then give both components the same values.
        let logsByDate = JournalDayData.preferredLogs(from: journalLogs)
        let totalsByDate = JournalDayData.totalsByDate(from: logsByDate)
        let selectedDay = Calendar.current.startOfDay(for: selectedDate)
        let log = logsByDate[selectedDay]
        let totals = totalsByDate[selectedDay] ?? .zero
        let progressByDate = totalsByDate.mapValues { $0.calorieProgress(goal: goals.dailyCalories) }
        let selectedCalorieState = OFJColor.journalCalorieState(
            for: totals.calorieProgress(goal: goals.dailyCalories)
        )
        let dayEntries = MealType.allCases.flatMap { log?.entries(for: $0) ?? [] }
        let inspectedEntry = dayEntries.first { $0.id == servingDrafts.selectedEntryID }

        NavigationStack {
            OFJPaneLayoutReader { layout, width in
                let showsPane = layout == .wide || (layout == .medium && inspectedEntry != nil)
                HStack(spacing: 0) {
                    journalColumn(
                        layout: layout,
                        log: log,
                        totals: totals,
                        progressByDate: progressByDate,
                        state: selectedCalorieState
                    )
                    if showsPane {
                        inspectorPane(entry: inspectedEntry, dayEntries: dayEntries)
                            .frame(width: layout.paneWidth(for: width))
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(OFJMotion.standardSpring, value: showsPane)
                .background {
                    if layout.isPad {
                        JournalAddCommands(onAction: performAddAction)
                    }
                }
                .onChange(of: layout, initial: true) { oldLayout, newLayout in
                    updateLayout(from: oldLayout, to: newLayout, hadPane: inspectedEntry != nil)
                }
            }
            .navigationTitle(selectedMonthAndYear)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if paneLayout.allowsSidePane {
                    // iPad's labeled Add replaces the radial + while two panes
                    // are possible; its items carry keyboard shortcuts.
                    ToolbarItem(id: "journal.add-menu", placement: .topBarTrailing) {
                        JournalAddMenu(onAction: performAddAction)
                    }
                }

                if !isShowingToday {
                    ToolbarItem(id: "journal.today", placement: .topBarTrailing) {
                        Button("Today", action: selectToday)
                            .keyboardShortcut("t", modifiers: .command)
                            .accessibilityIdentifier("journal.today")
                    }
                }

                // Separate, stable toolbar identities let the system animate
                // the Liquid Glass regrouping while keeping the gear alive.
                // Wrapping both controls in one conditional HStack makes the
                // toolbar treat the whole pill as replaceable content.
                ToolbarItem(id: "journal.settings", placement: .topBarTrailing) {
                    NavigationLink(value: JournalRoute.settings) {
                        Label("Settings", systemImage: "gearshape")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("journal.settings")
                }
            }
            .navigationDestination(for: JournalRoute.self) { route in
                switch route {
                case .settings:
                    // Preview and Debug ship the approved Modular Hub
                    // redesign; Release keeps the established form.
                    if SettingsHubFeature.isEnabled() {
                        SettingsHubView()
                    } else {
                        SettingsView()
                    }
                }
            }
            // Compact iPad windows push the same serving editor with Back.
            .navigationDestination(item: Binding(
                get: { paneLayout.pushesDetail && servingDrafts.isDetailPushed ? servingDrafts.selectedEntryID : nil },
                set: { if $0 == nil { servingDrafts.isDetailPushed = false } }
            )) { entryID in
                pushedInspector(entryID: entryID, dayEntries: dayEntries)
            }
        }
        #if DEBUG
        .task {
            // `-ofj-scan-review-demo` (UI-test mode only) opens the real scan
            // sheet on a synthetic camera for Lightbox recordings.
            guard ScanLightboxDemo.isActive, !ScanLightboxDemo.didOpenScan, presentedSheet == nil else { return }
            ScanLightboxDemo.didOpenScan = true
            try? await Task.sleep(for: .milliseconds(600))
            scanDate = selectedDate
            presentedSheet = .scan
        }
        #endif
        .onChange(of: selectedDate) { _, newDate in
            // A selection belongs to its day. Drafts stay, keyed by entry.
            let day = Calendar.current.startOfDay(for: newDate)
            let ids = Set(logsByDate[day]?.safeEntries.map(\.id) ?? [])
            if let selected = servingDrafts.selectedEntryID, !ids.contains(selected) {
                servingDrafts.clearSelection()
            }
        }
        .onChange(of: navigation.pendingJournalFocus?.id, initial: true) {
            acceptJournalFocus(logsByDate: logsByDate)
        }
        .sheet(item: $presentedSheet, onDismiss: {
            refreshInspectedDraft(in: dayEntries)
        }) { sheet in
            switch sheet {
            case .scan:
                ScanCaptureView(logDate: scanDate)
            case .manualEntry:
                ManualEntryView(defaultDate: selectedDate)
            case .editEntry(let entry):
                EditEntryView(entry: entry)
            case .foodBank:
                FoodBankView(logDate: selectedDate)
            case .containers:
                ContainerListView(logDate: selectedDate)
            }
        }
        // Processing overlay — shown after camera dismisses while Gemini analyzes
        .overlay {
            if scanService.isScanning {
                ZStack {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                    ScanProgressOverlay(
                        progressMessage: scanService.scanProgressMessage,
                        thinkingTrace: scanService.thinkingTrace,
                        thinkingTraceUpdateCount: scanService.thinkingTraceUpdateCount,
                        expectsThinkingTrace: scanService.expectsThinkingTrace
                    )
                }
                .transition(.opacity)
                .animation(.easeInOut(duration: 0.3), value: scanService.isScanning)
            }
        }
        // Scan error alert — shown when a background scan fails (quota, network, etc.)
        .alert(
            "Scan Failed",
            isPresented: Binding(
                get: { scanService.error != nil && !scanService.isScanning },
                set: { if !$0 { scanService.error = nil } }
            )
        ) {
            Button("OK", role: .cancel) {
                scanService.error = nil
            }
        } message: {
            Text(scanService.error?.localizedDescription ?? "An unknown error occurred.")
        }
        // When scan completes, show result card as a sheet
        .sheet(isPresented: Binding(
            get: { scanService.pendingResult != nil },
            set: { if !$0 { scanService.pendingResult = nil } }
        )) {
            if let entry = scanService.pendingResult {
                ScanResultSheet(entry: entry, logDate: scanDate)
            }
        }
    }

    // MARK: - Columns

    private func journalColumn(
        layout: OFJPaneLayout,
        log: DailyLog?,
        totals: JournalDayTotals,
        progressByDate: [Date: Double],
        state: OFJColor.JournalCalorieState
    ) -> some View {
        ZStack(alignment: .bottom) {
            JournalCalorieBackground(state: state)

            ScrollViewReader { proxy in
                // Replaced ScrollView+LazyVStack with List so that .swipeActions on
                // EntryRowView and MealSectionView actually fire — swipeActions is a
                // List-only modifier in SwiftUI and is silently ignored in a LazyVStack.
                List {
                    // Calendar strip — clear background, no separator, matches original padding
                    WeeklyCalendarStrip(
                        selectedDate: $selectedDate,
                        calorieProgressByDate: progressByDate
                    )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(OFJLayout.calendarListRowInsets)

                    // Macro summary card — tap to view full nutrition details
                    MacroSummaryBar(totals: totals, goals: goals)
                        .background {
                            NavigationLink("", destination: NutritionDetailView(referenceDate: selectedDate))
                                .opacity(0)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(OFJLayout.standardListRowInsets)

                    // Meal sections — MealSectionView returns a Section{} so each
                    // meal type becomes a sticky List section with its header
                    if let log, !log.safeEntries.isEmpty {
                        ForEach(MealType.allCases) { mealType in
                            MealSectionView(
                                mealType: mealType,
                                entries: log.entries(for: mealType),
                                onSelect: { entry in
                                    select(entry, layout: layout)
                                },
                                onDelete: { entry in
                                    deleteEntry(entry)
                                },
                                selectedEntryID: layout.isPad ? servingDrafts.selectedEntryID : nil,
                                draftedEntryIDs: layout.isPad ? draftedEntryIDs(in: log) : []
                            )
                        }
                    } else {
                        EmptyLogView(usesAddMenu: layout.allowsSidePane)
                            .padding(.top, OFJLayout.emptyStateTopPadding)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowInsets(EdgeInsets())
                    }

                    // Spacer so the last entry is never hidden behind the radial FAB
                    Color.clear
                        .frame(height: OFJLayout.journalBottomClearance)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onChange(of: servingDrafts.selectedEntryID) { _, id in
                    guard let id, layout.isPad else { return }
                    withAnimation(OFJMotion.standardSpring) { proxy.scrollTo(id) }
                }
            }

            if !layout.allowsSidePane {
                // Radial floating action menu — plus button with drag-to-action options
                RadialMenuButton(items: [
                    RadialMenuItem(
                        id: "foodbank",
                        label: "Saved Foods",
                        icon: "refrigerator",
                        color: OFJColor.foodBankAction,
                        action: { performAddAction(.foodBank) }
                    ),
                    RadialMenuItem(
                        id: "containers",
                        label: "Containers",
                        icon: "scalemass",
                        color: OFJColor.containerAction,
                        action: { performAddAction(.containers) }
                    ),
                    RadialMenuItem(
                        id: "manual",
                        label: "Manual",
                        icon: "pencil",
                        color: OFJColor.manualAction,
                        action: { performAddAction(.manual) }
                    ),
                    RadialMenuItem(
                        id: "scan",
                        label: "Scan",
                        icon: "camera.fill",
                        color: OFJColor.scanAction,
                        action: { performAddAction(.scan) }
                    ),
                ])
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func inspectorPane(entry: NutritionEntry?, dayEntries: [NutritionEntry]) -> some View {
        if let entry, let draft = servingDrafts.draft(for: entry.id) {
            ServingInspectorView(
                drafts: servingDrafts,
                entry: entry,
                draft: draft,
                dayEntries: dayEntries,
                presentation: .pane,
                onOpenFullEditor: { presentedSheet = .editEntry($0) },
                onStep: { stepSelection(by: $0, in: dayEntries) }
            )
            .id(entry.id)
        } else {
            JournalInspectorEmptyState(hasEntries: !dayEntries.isEmpty, onAction: performAddAction)
        }
    }

    @ViewBuilder
    private func pushedInspector(entryID: UUID, dayEntries: [NutritionEntry]) -> some View {
        if let entry = dayEntries.first(where: { $0.id == entryID }),
           let draft = servingDrafts.draft(for: entryID) {
            ServingInspectorView(
                drafts: servingDrafts,
                entry: entry,
                draft: draft,
                dayEntries: dayEntries,
                presentation: .pushed,
                onOpenFullEditor: { presentedSheet = .editEntry($0) },
                onStep: { stepSelection(by: $0, in: dayEntries) }
            )
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
        } else {
            ContentUnavailableView("Entry unavailable", systemImage: "fork.knife")
        }
    }

    // MARK: - Selection

    private func select(_ entry: NutritionEntry, layout: OFJPaneLayout) {
        guard layout.isPad else {
            // iPhone keeps the established edit sheet.
            selectedEntry = entry
            presentedSheet = .editEntry(entry)
            return
        }
        withAnimation(OFJMotion.standardSpring) {
            servingDrafts.select(entry)
        }
        if layout.pushesDetail {
            servingDrafts.isDetailPushed = true
        }
    }

    private func stepSelection(by delta: Int, in entries: [NutritionEntry]) {
        guard !entries.isEmpty else { return }
        let current = entries.firstIndex { $0.id == servingDrafts.selectedEntryID } ?? (delta > 0 ? -1 : entries.count)
        let next = min(max(current + delta, 0), entries.count - 1)
        withAnimation(OFJMotion.standardSpring) {
            servingDrafts.select(entries[next])
        }
    }

    private func draftedEntryIDs(in log: DailyLog) -> Set<UUID> {
        Set(log.safeEntries.map(\.id).filter { servingDrafts.hasUnsavedChanges($0) })
    }

    /// Moving between layouts keeps the selection and draft. Narrowing a
    /// window that showed the pane turns it into a pushed page; widening pops
    /// that page back into the pane.
    private func updateLayout(from oldLayout: OFJPaneLayout, to newLayout: OFJPaneLayout, hadPane: Bool) {
        paneLayout = newLayout
        if newLayout.pushesDetail {
            if oldLayout.allowsSidePane, hadPane { servingDrafts.isDetailPushed = true }
        } else {
            servingDrafts.isDetailPushed = false
        }
    }

    private func refreshInspectedDraft(in entries: [NutritionEntry]) {
        guard let id = servingDrafts.selectedEntryID else { return }
        guard let entry = entries.first(where: { $0.id == id }) else {
            servingDrafts.clearSelection()
            return
        }
        if !servingDrafts.hasUnsavedChanges(id) { servingDrafts.revert(entry) }
    }

    private func acceptJournalFocus(logsByDate: [Date: DailyLog]) {
        guard let request = navigation.takeJournalFocus() else { return }
        withAnimation(OFJMotion.standardSpring) {
            selectedDate = request.date
        }
        let day = Calendar.current.startOfDay(for: request.date)
        guard UIDevice.current.userInterfaceIdiom == .pad,
              let entryID = request.entryID,
              let entry = logsByDate[day]?.safeEntries.first(where: { $0.id == entryID })
        else { return }
        // Let the date change settle before selecting on the new day.
        Task { @MainActor in
            await Task.yield()
            select(entry, layout: paneLayout)
        }
    }

    private func performAddAction(_ action: JournalAddAction) {
        switch action {
        case .scan:
            scanDate = selectedDate
            presentedSheet = .scan
        case .manual:
            presentedSheet = .manualEntry
        case .containers:
            presentedSheet = .containers
        case .foodBank:
            presentedSheet = .foodBank
        }
    }

    private func selectToday() {
        withAnimation(OFJMotion.standardSpring) {
            selectedDate = AppPresentationDate.now
        }
    }

    private func deleteEntry(_ entry: NutritionEntry) {
        servingDrafts.forget(entry.id)
        nutritionStore.delete(entry)
    }
}

struct JournalCalorieBackground: View {
    @Environment(\.journalPalette) private var palette
    var radiusScale: CGFloat = 1
    let state: OFJColor.JournalCalorieState
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            colorScheme == .dark
                ? Color(red: 0.035, green: 0.035, blue: 0.04)
                : Color.white

            RadialGradient(
                stops: zip(state.backgroundGradientColors(for: colorScheme, palette: palette), OFJLayout.journalGradientLocations)
                    .map { Gradient.Stop(color: $0.0, location: $0.1) },
                center: .top,
                startRadius: 16 * radiusScale,
                endRadius: OFJLayout.journalGradientEndRadius * radiusScale
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Sheet Enum

enum DailyLogSheet: Identifiable {
    case scan
    case manualEntry
    case editEntry(NutritionEntry)
    case foodBank
    case containers

    var id: String {
        switch self {
        case .scan: "scan"
        case .manualEntry: "manualEntry"
        case .editEntry(let e): "edit-\(e.id)"
        case .foodBank: "foodBank"
        case .containers: "containers"
        }
    }
}

// MARK: - Scan Result Sheet

/// Wraps ScanResultCard in a sheet presented after background scanning completes.
/// Handles log-only, log+save, and retake actions.
private struct ScanResultSheet: View {
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(ScanService.self) private var scanService
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    @Environment(\.dismiss) private var dismiss

    @Bindable var entry: NutritionEntry
    let logDate: Date
    @State private var mealTypeWasEdited = false
    @State private var didApplyDefaultMealType = false
    @State private var savedFoodToTrack: SavedFood?

    var body: some View {
        ScanResultCard(
            entry: entry,
            onConfirm: {
                // Log entry only — no Food Bank save
                applyMealTypeForLog()
                nutritionStore.log(entry, to: logDate)
                scanService.pendingResult = nil
                dismiss()
            },
            onConfirmAndSave: {
                // Explicitly log and save, linking the journal entry back to
                // the new Food Bank row for future last-used defaults.
                applyMealTypeForLog()
                let saved = saveReviewedFood()
                entry.savedFoodID = saved.id
                nutritionStore.log(entry, to: logDate)

                scanService.pendingResult = nil
                dismiss()
            },
            onSaveAndTrack: {
                // This action intentionally does not log to the journal. The
                // button says exactly which two persistent actions it performs.
                savedFoodToTrack = saveReviewedFood()
            },
            onRetake: {
                scanService.pendingResult = nil
                dismiss()
            },
            onRedo: scanService.lastSubmittedScan == nil ? nil : {
                scanService.pendingResult = nil
                scanService.redoLastScanInBackground()
                dismiss()
            },
            onMealTypeEdited: {
                mealTypeWasEdited = true
            }
        )
        .onAppear {
            applyDefaultMealTypeIfNeeded()
        }
        .sheet(item: $savedFoodToTrack, onDismiss: finishScanResult) { food in
            NewContainerSheet(preselectedFood: food, logDate: logDate)
        }
    }

    private func applyDefaultMealTypeIfNeeded() {
        guard !didApplyDefaultMealType else { return }
        entry.mealType = mealTimeSettings.mealType()
        didApplyDefaultMealType = true
    }

    private func applyMealTypeForLog() {
        guard !mealTypeWasEdited else { return }
        entry.mealType = mealTimeSettings.mealType()
    }

    private func saveReviewedFood() -> SavedFood {
        let saved = SavedFood(from: entry)
        nutritionStore.addSavedFood(saved, mirrorReason: "scan_save_to_food_bank")
        return saved
    }

    private func finishScanResult() {
        scanService.pendingResult = nil
        dismiss()
    }

}

// MARK: - Scan Progress Overlay

private struct ScanProgressOverlay: View {
    let progressMessage: String
    let thinkingTrace: [String]
    let thinkingTraceUpdateCount: Int
    let expectsThinkingTrace: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s14) {
            HStack(spacing: OFJSpace.s12) {
                ProgressView()
                    .controlSize(.large)
                    .tint(.white)

                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text("Analyzing...")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(progressMessage)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.75))
                }
            }

            if expectsThinkingTrace || !thinkingTrace.isEmpty {
                VStack(alignment: .leading, spacing: OFJSpace.s8) {
                    Label("Analyzing", systemImage: "brain.head.profile")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))

                    Text("Analysis steps: \(thinkingTraceUpdateCount)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.65))

                    if thinkingTrace.isEmpty {
                        Text("Waiting for analysis...")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.65))
                    } else {
                        ForEach(Array(thinkingTrace.enumerated()), id: \.offset) { _, trace in
                            Text(trace)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.78))
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.top, OFJSpace.s2)
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
        .padding(OFJSpace.s24)
        .glassEffect(in: .rect(cornerRadius: OFJRadius.card))
        .padding(.horizontal, OFJSpace.s24)
    }
}

// MARK: - Empty State

private struct EmptyLogView: View {
    var usesAddMenu = false

    var body: some View {
        VStack(spacing: OFJSpace.s16) {
            Image(systemName: "fork.knife.circle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No meals logged")
                .font(.title3)
                .fontWeight(.semibold)
            Text(usesAddMenu ? "Choose Add in the toolbar to log your first meal." : "Tap + below to log your first meal.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, OFJSpace.s40)
        }
    }
}

#Preview("With Entries") {
    let container = ModelContainer.preview
    let store = NutritionStore(modelContext: container.mainContext)
    DailyLogView()
        .modelContainer(container)
        .environment(store)
        .environment(HealthKitService())
        .environment(UserGoals())
        .environment(MealTimeSettings())
}

#Preview("Empty") {
    let schema = Schema([NutritionEntry.self, DailyLog.self])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])
    let store = NutritionStore(modelContext: container.mainContext)
    DailyLogView()
        .modelContainer(container)
        .environment(store)
        .environment(HealthKitService())
        .environment(UserGoals())
        .environment(MealTimeSettings())
}
