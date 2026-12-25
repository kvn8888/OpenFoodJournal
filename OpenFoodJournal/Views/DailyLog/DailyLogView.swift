// Macros — Food Journaling App
// AGPL-3.0 License

import SwiftUI
import SwiftData

enum JournalRoute: CaseIterable, Hashable {
    case settings
}

struct DailyLogView: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(ScanService.self) private var scanService
    @Environment(UserGoals.self) private var goals

    @Query private var journalLogs: [DailyLog]
    @Query private var preferences: [Preferences]

    @State private var selectedDate: Date = AppPresentationDate.now
    @State private var presentedSheet: DailyLogSheet?
    @State private var selectedEntry: NutritionEntry?
    // Captures the selected date when the user opens the scan camera,
    // so the result is logged to the correct day even if the calendar changes.
    @State private var scanDate: Date = AppPresentationDate.now
    // iPad overview: which tracked nutrient the per-meal breakdown explains,
    // and which meal was just jumped to from that breakdown.
    @State private var focusedNutrientID = MacroNutrientID.protein.rawValue
    @State private var highlightedMeal: MealType?
    // Settings → Experiments (Preview and Debug, iPad only).
    @AppStorage(JournalPadDesign.storageKey) private var storedPadDesign = JournalPadDesign.current.rawValue
    @AppStorage(JournalTableArrangement.storageKey) private var storedArrangement = JournalTableArrangement.byMeal.rawValue
    @State private var padNutrientID = MacroNutrientID.calories.rawValue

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
        // Derive once per render, then give every component the same values.
        let logsByDate = JournalDayData.preferredLogs(from: journalLogs)
        let totalsByDate = JournalDayData.totalsByDate(from: logsByDate)
        let selectedDay = Calendar.current.startOfDay(for: selectedDate)
        let log = logsByDate[selectedDay]
        let totals = totalsByDate[selectedDay] ?? .zero
        let progressByDate = totalsByDate.mapValues { $0.calorieProgress(goal: goals.dailyCalories) }
        let selectedCalorieProgress = totals.calorieProgress(goal: goals.dailyCalories)

        NavigationStack {
            OFJTabletLayoutReader { layout, _ in
                // iPhone and narrow iPad windows always keep the iPhone Journal.
                let padDesign = layout.isTablet ? JournalPadDesign.resolved(stored: storedPadDesign) : .current
                ZStack(alignment: .bottom) {
                    JournalCalorieBackground(progress: selectedCalorieProgress)

                    switch layout {
                    case .stacked where padDesign != .current, .split where padDesign != .current:
                        experimentalJournal(padDesign, log: log, totals: totals, progressByDate: progressByDate)
                    case .compact:
                        phoneJournal(log: log, totals: totals, progressByDate: progressByDate)
                        radialMenu
                    case .stacked:
                        stackedJournal(log: log, totals: totals, progressByDate: progressByDate)
                        radialMenu
                    case .split:
                        splitJournal(log: log, totals: totals, progressByDate: progressByDate)
                    }
                }
                .toolbar {
                    if layout.isTablet {
                        // iPad: a labeled, keyboard-reachable Add menu complements
                        // the radial button, which stays the touch accelerator.
                        ToolbarItem(id: "journal.add-menu", placement: .topBarTrailing) {
                            // The experimental designs have no radial button, so
                            // the toolbar says what + does.
                            addMenu(showsTitle: padDesign != .current)
                        }
                    }
                }
                .navigationTitle(selectedMonthAndYear)
                // The experimental designs draw the full date beside the week strip.
                .navigationBarTitleDisplayMode(padDesign == .current ? .large : .inline)
                .toolbar(removing: padDesign == .current ? nil : .title)
            }
            .toolbar {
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
        .sheet(item: $presentedSheet) { sheet in
            switch sheet {
            case .scan:
                ScanCaptureView(logDate: scanDate)
            case .manualEntry:
                ManualEntryView(defaultDate: selectedDate)
            case .editEntry(let entry):
                EditEntryView(entry: entry)
            case .foodBank:
                FoodBankView(logDate: selectedDate)
                    .environment(\.closeFoodBrowsersForAssistant, { presentedSheet = nil })
            case .foodBankForMeal(let meal):
                FoodBankView(logDate: selectedDate)
                    .environment(\.closeFoodBrowsersForAssistant, { presentedSheet = nil })
                    .environment(\.preferredMealType, meal)
            case .containers:
                ContainerListView(logDate: selectedDate)
            case .logSuggestion(let food, let recommendation):
                LogFoodSheet(
                    food: food,
                    logDate: selectedDate,
                    initialQuantity: recommendation.quantity,
                    initialUnit: recommendation.unit
                )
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

    // MARK: - Layouts

    /// iPhone and narrow iPad windows: the established single-column Journal.
    private func phoneJournal(
        log: DailyLog?,
        totals: JournalDayTotals,
        progressByDate: [Date: Double]
    ) -> some View {
        // Replaced ScrollView+LazyVStack with List so that .swipeActions on
        // EntryRowView and MealSectionView actually fire — swipeActions is a
        // List-only modifier in SwiftUI and is silently ignored in a LazyVStack.
        List {
            // Calendar strip — clear background, no separator, matches original padding
            calendarRow(progressByDate: progressByDate)

            // Macro summary card — tap to view full nutrition details
            MacroSummaryBar(totals: totals, goals: goals)
                .background {
                    NavigationLink("", destination: NutritionDetailView(referenceDate: selectedDate))
                        .opacity(0)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(OFJLayout.standardListRowInsets)

            mealRows(log: log)

            // Spacer so the last entry is never hidden behind the radial FAB
            bottomClearance
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    /// iPad portrait / medium windows: one short row of goal tiles, then the
    /// meals, then the context cards side by side at the end of the day.
    private func stackedJournal(
        log: DailyLog?,
        totals: JournalDayTotals,
        progressByDate: [Date: Double]
    ) -> some View {
        ScrollViewReader { proxy in
            List {
                calendarRow(progressByDate: progressByDate)

                JournalGoalBand(totals: totals, focusedNutrientID: $focusedNutrientID)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: OFJSpace.s4, leading: 20, bottom: OFJSpace.s8, trailing: 20))

                mealRows(log: log)

                if log.map({ !$0.safeEntries.isEmpty }) == true {
                    HStack(alignment: .top, spacing: OFJSpace.s16) {
                        contributionCard(log: log, totals: totals)
                            .frame(maxWidth: .infinity)
                        JournalShelfFitsCard(date: selectedDate) { food, recommendation in
                            presentedSheet = .logSuggestion(food, recommendation)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.top, OFJSpace.s12)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                }

                bottomClearance
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .onChange(of: highlightedMeal) { _, meal in
                scroll(proxy, to: meal, in: log)
            }
        }
    }

    /// iPad landscape / wide windows: the day's meals lead; the overview of
    /// remaining goals, per-meal sources and Shelf fits sits alongside.
    private func splitJournal(
        log: DailyLog?,
        totals: JournalDayTotals,
        progressByDate: [Date: Double]
    ) -> some View {
        HStack(alignment: .top, spacing: OFJTabletMetrics.columnGutter) {
            ZStack(alignment: .bottom) {
                ScrollViewReader { proxy in
                    List {
                        calendarRow(progressByDate: progressByDate)
                        mealRows(log: log)
                        bottomClearance
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .onChange(of: highlightedMeal) { _, meal in
                        scroll(proxy, to: meal, in: log)
                    }
                }
                radialMenu
            }
            .frame(maxWidth: .infinity)

            JournalDayOverviewColumn(
                date: selectedDate,
                log: log,
                totals: totals,
                focusedNutrientID: $focusedNutrientID,
                onSelectMeal: { meal in highlight(meal) },
                onLogSuggestion: { food, recommendation in
                    presentedSheet = .logSuggestion(food, recommendation)
                }
            )
            .frame(width: OFJTabletMetrics.overviewColumnWidth)
        }
        .padding(.trailing, OFJTabletMetrics.columnGutter)
    }

    /// Focus or Table, from Settings → Experiments.
    private func experimentalJournal(
        _ design: JournalPadDesign,
        log: DailyLog?,
        totals: JournalDayTotals,
        progressByDate: [Date: Double]
    ) -> some View {
        JournalPadView(
            design: design,
            arrangement: .resolved(stored: storedArrangement),
            selectedDate: $selectedDate,
            nutrientID: $padNutrientID,
            log: log,
            totals: totals,
            progressByDate: progressByDate,
            actions: JournalPadActions(
                edit: { entry in
                    selectedEntry = entry
                    presentedSheet = .editEntry(entry)
                },
                delete: { entry in withAnimation(OFJMotion.standardSpring) { deleteEntry(entry) } },
                add: { meal in presentedSheet = .foodBankForMeal(meal) },
                logSuggestion: { food, recommendation in
                    presentedSheet = .logSuggestion(food, recommendation)
                }
            )
        )
    }

    private func calendarRow(progressByDate: [Date: Double]) -> some View {
        WeeklyCalendarStrip(
            selectedDate: $selectedDate,
            calorieProgressByDate: progressByDate
        )
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .listRowInsets(OFJLayout.calendarListRowInsets)
    }

    // Meal sections — MealSectionView returns a Section{} so each
    // meal type becomes a sticky List section with its header
    @ViewBuilder
    private func mealRows(log: DailyLog?) -> some View {
        if let log, !log.safeEntries.isEmpty {
            ForEach(MealType.allCases) { mealType in
                MealSectionView(
                    mealType: mealType,
                    entries: log.entries(for: mealType),
                    isHighlighted: highlightedMeal == mealType,
                    onSelect: { entry in
                        selectedEntry = entry
                        presentedSheet = .editEntry(entry)
                    },
                    onDelete: { entry in
                        deleteEntry(entry)
                    }
                )
            }
        } else {
            EmptyLogView()
                .padding(.top, OFJLayout.emptyStateTopPadding)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowInsets(EdgeInsets())
        }
    }

    private var bottomClearance: some View {
        Color.clear
            .frame(height: OFJLayout.journalBottomClearance)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func contributionCard(log: DailyLog?, totals: JournalDayTotals) -> some View {
        let nutrient = JournalNutrientCatalog.tracked(
            slotIDs: JournalNutrientCatalog.slotIDs(preferences.first), totals: totals, goals: goals
        ).first { $0.id == focusedNutrientID }
            ?? JournalNutrientCatalog.calories(totals: totals, goals: goals)
        return JournalMealContributionCard(
            nutrient: nutrient,
            contributions: JournalMealContribution.make(log: log, nutrientID: nutrient.id),
            onSelectMeal: { meal in highlight(meal) }
        )
    }

    // Radial floating action menu — plus button with drag-to-action options
    private var radialMenu: some View {
        RadialMenuButton(items: [
            RadialMenuItem(
                id: "foodbank",
                label: foodCollectionName.title,
                icon: "refrigerator",
                color: OFJColor.foodBankAction,
                action: { presentedSheet = .foodBank }
            ),
            RadialMenuItem(
                id: "containers",
                label: "Containers",
                icon: "scalemass",
                color: OFJColor.containerAction,
                action: { presentedSheet = .containers }
            ),
            RadialMenuItem(
                id: "manual",
                label: "Manual",
                icon: "pencil",
                color: OFJColor.manualAction,
                action: { presentedSheet = .manualEntry }
            ),
            RadialMenuItem(
                id: "scan",
                label: "Scan",
                icon: "camera.fill",
                color: OFJColor.scanAction,
                action: {
                    scanDate = selectedDate
                    presentedSheet = .scan
                }
            ),
        ])
    }

    private func addMenu(showsTitle: Bool) -> some View {
        Menu {
            Button {
                scanDate = selectedDate
                presentedSheet = .scan
            } label: {
                Label("Scan", systemImage: "camera.fill")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            Button { presentedSheet = .manualEntry } label: {
                Label("Manual Entry", systemImage: "pencil")
            }
            .keyboardShortcut("n", modifiers: .command)
            Button { presentedSheet = .containers } label: {
                Label("Containers", systemImage: "scalemass")
            }
            Button { presentedSheet = .foodBank } label: {
                Label(foodCollectionName.fromTitle, systemImage: "refrigerator")
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
        } label: {
            if showsTitle {
                HStack(spacing: OFJSpace.s6) {
                    Image(systemName: "plus")
                    Text("Add food")
                }
                .padding(.horizontal, OFJSpace.s4)
            } else {
                Label("Add", systemImage: "plus")
            }
        }
        .accessibilityIdentifier("journal.add-menu")
    }

    private func highlight(_ meal: MealType) {
        withAnimation(OFJMotion.standardSpring) { highlightedMeal = meal }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.6))
            if highlightedMeal == meal {
                withAnimation(OFJMotion.standardFade) { highlightedMeal = nil }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to meal: MealType?, in log: DailyLog?) {
        guard let meal, let first = log?.entries(for: meal).first else { return }
        withAnimation(OFJMotion.standardSpring) {
            proxy.scrollTo(first.id, anchor: .top)
        }
    }

    private func selectToday() {
        withAnimation(OFJMotion.standardSpring) {
            selectedDate = AppPresentationDate.now
        }
    }

    private func deleteEntry(_ entry: NutritionEntry) {
        nutritionStore.delete(entry)
    }
}

struct JournalCalorieBackground: View {
    @Environment(\.journalPalette) private var palette
    var radiusScale: CGFloat = 1
    private let state: OFJColor.JournalCalorieState
    private let progress: Double?
    @Environment(\.colorScheme) private var colorScheme

    init(radiusScale: CGFloat = 1, state: OFJColor.JournalCalorieState) {
        self.radiusScale = radiusScale
        self.state = state
        self.progress = nil
    }

    init(radiusScale: CGFloat = 1, progress: Double) {
        self.radiusScale = radiusScale
        self.state = OFJColor.journalCalorieState(for: progress)
        self.progress = progress
    }

    var body: some View {
        let state = progress.map { JournalGradientPreset.backgroundState(for: $0, palette: palette) } ?? self.state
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
    case foodBankForMeal(MealType)
    case containers
    case logSuggestion(SavedFood, ShelfRecommendation)

    var id: String {
        switch self {
        case .scan: "scan"
        case .manualEntry: "manualEntry"
        case .editEntry(let e): "edit-\(e.id)"
        case .foodBank: "foodBank"
        case .foodBankForMeal(let meal): "foodBank-\(meal.rawValue)"
        case .containers: "containers"
        case .logSuggestion(let food, _): "shelf-\(food.id)"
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
    var body: some View {
        VStack(spacing: OFJSpace.s16) {
            Image(systemName: "fork.knife.circle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("No meals logged")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Tap + below to log your first meal.")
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
