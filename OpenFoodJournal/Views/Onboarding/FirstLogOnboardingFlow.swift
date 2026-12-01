// OpenFoodJournal — First Log onboarding
// AGPL-3.0 License
//
// Learn by doing. The person logs one sample food with the Journal's real
// press-and-drag + button, watches the day summary respond, then sets
// targets and the optional connections one at a time. Practice entries live
// only in view state and are never written to the journal.

import SwiftUI

struct FirstLogOnboardingFlow: View {
    @Environment(HealthKitService.self) private var healthKit
    @Environment(\.journalPalette) private var palette
    @Environment(UserGoals.self) private var userGoals
    @Environment(\.dismiss) private var dismiss
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    enum Step: Hashable {
        case practice
        case targets
        case assistantSetup
    }

    @State private var path: [Step] = []
    @State private var goals = OnboardingGoalDraft(calories: 2000, protein: 150, carbs: 200, fat: 65)
    @State private var goalsLoaded = false
    @State private var enableHealth = false
    @State private var reviewedGoals = false
    @State private var savedProviders: Set<AssistantProvider> = []


    var body: some View {
        // iPad (Design A): a short progress rail beside the one active step.
        // The flow keeps one structural identity in every layout, so rotating
        // or resizing mid-step never resets practice entries or goal drafts.
        OFJTabletLayoutReader { layout, _ in
            HStack(spacing: 0) {
                if layout.isTablet {
                    FirstLogProgressRail(
                        titles: Self.stepTitles,
                        current: currentStepIndex,
                        onSelect: returnToStep
                    )
                    .frame(width: OFJTabletMetrics.onboardingRailWidth)
                    Divider().ignoresSafeArea()
                }
                // Beside the rail the step fills the remaining width; alone
                // (iPhone, narrow windows) it keeps its readable cap.
                flow(maxWidth: layout.isTablet ? .infinity : 760)
            }
        }
        .interactiveDismissDisabled()
        .onAppear {
            // Replaying from Settings starts from the person's stored goals.
            guard !goalsLoaded else { return }
            goals = OnboardingGoalDraft(userGoals)
            goalsLoaded = true
        }
    }

    static let stepTitles = ["Welcome", "Practice log", "Daily targets", "Assistant"]

    private func index(of step: Step) -> Int {
        switch step {
        case .practice: 1
        case .targets: 2
        case .assistantSetup: 3
        }
    }

    private var currentStepIndex: Int {
        path.last.map(index(of:)) ?? 0
    }

    /// Rail taps only go back; later steps unlock through each step's own action.
    private func returnToStep(_ target: Int) {
        guard target < currentStepIndex else { return }
        withAnimation(OFJMotion.standardSpring) {
            path = Array(path.prefix { index(of: $0) <= target })
        }
    }

    private func flow(maxWidth: CGFloat) -> some View {
        NavigationStack(path: $path) {
            FirstLogWelcomeView(
                onStart: { path.append(.practice) },
                onSkip: { path.append(.targets) }
            )
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .practice:
                    FirstLogPracticeView(goals: goals) {
                        path.append(.targets)
                    }
                case .targets:
                    FirstLogTargetsView(
                        draft: $goals,
                        onContinue: {
                            reviewedGoals = true
                            path.append(.assistantSetup)
                        },
                        onSkip: {
                            reviewedGoals = false
                            path.append(.assistantSetup)
                        }
                    )
                case .assistantSetup:
                    Form {
                        OnboardingAIKeySections(savedProviders: $savedProviders)
                        Section {
                            NavigationLink {
                                JournalBackgroundPresetsPage()
                            } label: {
                                LabeledContent("Background gradient", value: JournalGradientPreset.displayName(for: palette))
                            }
                            .accessibilityIdentifier("onboarding.background-gradient")
                        } header: {
                            Text("Appearance (optional)")
                        } footer: {
                            Text("You can skip this and keep your current colors. The gradient can be changed later in Settings.")
                        }
                        if OFJBuildEnvironment.current == .release {
                            Section {
                                Toggle("Sync with Apple Health", isOn: $enableHealth)
                            } footer: {
                                Text("If you enable sync, you can choose which nutrition data to share when you finish.")
                            }
                        }
                    }
                    .navigationTitle("Assistant")
                    .safeAreaInset(edge: .bottom) {
                        OnboardingPrimaryButton(title: "Start Journaling", identifier: "onboarding.finish", action: finish)
                    }
                }
            }
        }
        .frame(maxWidth: maxWidth)
        .frame(maxWidth: .infinity)
    }

    private func finish() {
        if reviewedGoals { goals.write(to: userGoals) }
        if enableHealth && OFJBuildEnvironment.current == .release {
            UserDefaults.standard.set(true, forKey: "healthkit.enabled")
            Task { await healthKit.requestAuthorization() }
        }
        withAnimation(OFJMotion.standardFade) {
            hasCompletedOnboarding = true
        }
        dismiss()
    }
}

// MARK: - iPad progress rail (Design A)

private struct FirstLogProgressRail: View {
    let titles: [String]
    let current: Int
    let onSelect: (Int) -> Void

    private var displayName: String {
        Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? OFJBuildEnvironment.current.displayName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s16) {
            HStack(spacing: OFJSpace.s12) {
                Image("AppIconImage")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text("Set up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(displayName)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, OFJSpace.s8)

            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                    Button { onSelect(index) } label: {
                        HStack(spacing: OFJSpace.s12) {
                            ZStack {
                                Circle()
                                    .fill(index == current ? Color.accentColor : Color.primary.opacity(0.08))
                                if index < current {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    Text("\(index + 1)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(index == current ? Color.white : Color.secondary)
                                }
                            }
                            .frame(width: 28, height: 28)
                            Text(title)
                                .font(.body.weight(index == current ? .semibold : .regular))
                                .foregroundStyle(index <= current ? .primary : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, OFJSpace.s8)
                        .frame(minHeight: OFJLayout.minimumHitTarget)
                        .background {
                            RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                                .fill(index == current ? Color.accentColor.opacity(0.10) : Color.clear)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    // Back-only: later steps unlock through each step's action.
                    // Not `.disabled`, which would dim the current step.
                    .allowsHitTesting(index < current)
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Step \(index + 1) of \(titles.count), \(title)")
                    .accessibilityValue(index < current ? "Completed" : (index == current ? "Current" : "Not started"))
                    .accessibilityHint(index < current ? "Returns to this step." : "")
                    .accessibilityAddTraits(index == current ? .isSelected : [])
                    .accessibilityIdentifier("onboarding.step.\(index)")
                }
            }

            Text("Practice entries stay on this screen. Nothing is saved to your journal until you finish.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, OFJSpace.s8)
            Spacer()
        }
        .padding(OFJSpace.s20)
        .background(Color(.secondarySystemBackground).opacity(0.6).ignoresSafeArea())
        .animation(OFJMotion.standardSpring, value: current)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.rail")
    }
}

// MARK: - Welcome

private struct FirstLogWelcomeView: View {
    let onStart: () -> Void
    let onSkip: () -> Void

    private var displayName: String {
        if OFJBuildEnvironment.current == .release { return "OpenFoodJournal" }
        return Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? OFJBuildEnvironment.current.displayName
    }

    var body: some View {
        VStack(spacing: OFJSpace.s16) {
            Spacer()

            Image("AppIconImage")
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: OFJRadius.card, style: .continuous))
                .accessibilityHidden(true)

            VStack(spacing: OFJSpace.s8) {
                Text(displayName)
                    .font(.largeTitle.bold())
                if let badge = OFJBuildEnvironment.current.shortBadge {
                    Text(badge)
                        .font(.caption.bold())
                        .tracking(1)
                        .foregroundStyle(.orange)
                }
            }

            Text("Start by logging one meal with a sample food. Nothing you add while practicing is saved.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, OFJSpace.s24)

            Spacer()

            OnboardingPrimaryButton(title: "Log a Sample Meal", identifier: "onboarding.start", action: onStart)
            Button("Skip Practice", action: onSkip)
                .font(.body.weight(.medium))
                .padding(.bottom, OFJSpace.s16)
                .accessibilityIdentifier("onboarding.skipPractice")
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Practice

struct PracticeFood: Identifiable, Hashable {
    let id: String
    let emoji: String
    let name: String
    let servingName: String
    let calories: Double
    let protein: Double
    let carbs: Double
    let fat: Double

    /// Clearly synthetic sample foods for practice only.
    static let samples: [PracticeFood] = [
        PracticeFood(id: "yogurt", emoji: "🥣", name: "Greek yogurt & berries", servingName: "bowl",
                     calories: 210, protein: 18, carbs: 28, fat: 3),
        PracticeFood(id: "sandwich", emoji: "🥪", name: "Turkey sandwich", servingName: "sandwich",
                     calories: 420, protein: 28, carbs: 44, fat: 14),
        PracticeFood(id: "oatmeal", emoji: "🍌", name: "Oatmeal with banana", servingName: "bowl",
                     calories: 300, protein: 9, carbs: 58, fat: 5),
    ]
}

struct PracticeEntry: Identifiable, Equatable {
    let id = UUID()
    let food: PracticeFood
    let servings: Double
    let meal: MealType

    var calories: Double { food.calories * servings }
    var protein: Double { food.protein * servings }
    var carbs: Double { food.carbs * servings }
    var fat: Double { food.fat * servings }
}

private enum PracticeCoach: Equatable {
    case start
    case scan
    case manual
    case containers
    case logged(MealType)

    func title(collection: FoodCollectionName) -> String {
        switch self {
        case .start: "Hold +, then slide to \(collection.title)"
        case .scan: "Scan opens the camera"
        case .manual: "Manual starts a blank entry"
        case .containers: "Containers log what you ate from a container"
        case .logged(let meal): "Logged to \(meal.rawValue)"
        }
    }

    func detail(collection: FoodCollectionName) -> String {
        switch self {
        case .start:
            "Or tap + and choose \(collection.title)."
        case .scan:
            "Scan Food, Barcode and Food Label start there. iOS asks for camera access the first time. For practice, choose \(collection.title)."
        case .manual:
            "Type a name and nutrition by hand. For practice, choose \(collection.title)."
        case .containers:
            "Weigh it before and after to log the difference. For practice, choose \(collection.title)."
        case .logged:
            "Your day fills in as you log, toward the targets you set next."
        }
    }

    var systemImage: String {
        switch self {
        case .start: "hand.draw"
        case .scan: "camera"
        case .manual: "pencil"
        case .containers: "scalemass"
        case .logged: "checkmark.circle.fill"
        }
    }
}

struct FirstLogPracticeView: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    let goals: OnboardingGoalDraft
    let onContinue: () -> Void

    @Environment(MealTimeSettings.self) private var mealTimes
    @State private var entries: [PracticeEntry] = []
    @State private var coach: PracticeCoach = .start
    @State private var showingFoodBank = false

    private var totals: JournalDayTotals {
        var totals = JournalDayTotals()
        for entry in entries {
            totals.calories += entry.calories
            totals.protein += entry.protein
            totals.carbs += entry.carbs
            totals.fat += entry.fat
        }
        return totals
    }

    var body: some View {
        let state = OFJColor.journalCalorieState(for: totals.calorieProgress(goal: goals.calories))

        ZStack(alignment: .bottom) {
            JournalCalorieBackground(state: state)
                .animation(OFJMotion.standardFade, value: state)

            ScrollView {
                VStack(spacing: OFJSpace.s16) {
                    coachCard
                    OnboardingDaySummary(totals: totals, goals: goals)
                    ForEach(entries) { entry in
                        PracticeEntryRow(entry: entry)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .padding(.horizontal, OFJSpace.s16)
                .padding(.top, OFJSpace.s8)
                .padding(.bottom, OFJLayout.journalBottomClearance)
            }
            .scrollBounceBehavior(.basedOnSize)

            RadialMenuButton(items: [
                RadialMenuItem(id: "foodbank", label: foodCollectionName.title, icon: "refrigerator",
                               color: OFJColor.foodBankAction) { showingFoodBank = true },
                RadialMenuItem(id: "containers", label: "Containers", icon: "scalemass",
                               color: OFJColor.containerAction) { show(.containers) },
                RadialMenuItem(id: "manual", label: "Manual", icon: "pencil",
                               color: OFJColor.manualAction) { show(.manual) },
                RadialMenuItem(id: "scan", label: "Scan", icon: "camera.fill",
                               color: OFJColor.scanAction) { show(.scan) },
            ])
        }
        .navigationTitle("Practice")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Skip", action: onContinue)
                        .accessibilityIdentifier("onboarding.practice.skip")
                }
            }
        }
        .sheet(isPresented: $showingFoodBank) {
            PracticeFoodBankSheet(defaultMeal: mealTimes.mealType()) { entry in
                showingFoodBank = false
                withAnimation(OFJMotion.standardSpring.delay(0.35)) {
                    entries.append(entry)
                    coach = .logged(entry.meal)
                }
            }
        }
    }

    private var coachCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(alignment: .top, spacing: OFJSpace.s12) {
                Image(systemName: coach.systemImage)
                    .font(.title3)
                    .foregroundStyle(isLogged ? Color.green : Color.accentColor)
                    .frame(width: 28)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: OFJSpace.s4) {
                    Text(coach.title(collection: foodCollectionName))
                        .font(.headline)
                    Text(coach.detail(collection: foodCollectionName))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if isLogged {
                Button(action: onContinue) {
                    Text("Continue")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .accessibilityIdentifier("onboarding.practice.continue")
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .padding(OFJSpace.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: OFJRadius.card))
        .animation(OFJMotion.standardSpring, value: coach)
        .accessibilityElement(children: .contain)
    }

    private var isLogged: Bool {
        if case .logged = coach { return true }
        return false
    }

    private func show(_ next: PracticeCoach) {
        // After a successful log, explanations of other actions should not
        // hide the Continue step.
        guard !isLogged else { return }
        withAnimation(OFJMotion.standardSpring) { coach = next }
    }
}

private struct PracticeEntryRow: View {
    let entry: PracticeEntry

    var body: some View {
        HStack(spacing: OFJSpace.s12) {
            Text(entry.food.emoji)
                .font(.title2)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                Text(entry.food.name)
                    .font(OFJType.rowTitle)
                    .lineLimit(1)
                Text("\(entry.meal.rawValue) · \(Int(entry.calories)) kcal")
                    .font(OFJType.rowSubtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: OFJSpace.s8)
            FoodMacroPill(protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
        }
        .padding(.vertical, OFJSpace.s4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Practice Food Bank

private struct PracticeFoodBankSheet: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    let defaultMeal: MealType
    let onAdd: (PracticeEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PracticeFood.samples) { food in
                        NavigationLink(value: food) {
                            HStack(spacing: OFJSpace.s12) {
                                Text(food.emoji)
                                    .font(.title2)
                                    .frame(width: 40, height: 40)
                                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                                    Text(food.name)
                                        .font(OFJType.rowTitle)
                                    Text("1 \(food.servingName) · \(Int(food.calories)) kcal")
                                        .font(OFJType.rowSubtitle)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .accessibilityIdentifier("onboarding.sample.\(food.id)")
                    }
                } header: {
                    Text("Sample foods")
                } footer: {
                    Text("Foods you scan or save appear here.")
                }
            }
            .navigationTitle(foodCollectionName.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .navigationDestination(for: PracticeFood.self) { food in
                PracticeLogFoodView(food: food, defaultMeal: defaultMeal, onAdd: onAdd)
            }
        }
    }
}

private struct PracticeLogFoodView: View {
    let food: PracticeFood
    let onAdd: (PracticeEntry) -> Void

    @State private var servings: Double = 1
    @State private var meal: MealType

    init(food: PracticeFood, defaultMeal: MealType, onAdd: @escaping (PracticeEntry) -> Void) {
        self.food = food
        self.onAdd = onAdd
        _meal = State(initialValue: defaultMeal)
    }

    private var servingsText: String {
        let amount = servings.formatted(.number.precision(.fractionLength(0...1)))
        return "\(amount) \(food.servingName)\(servings == 1 ? "" : "s")"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: OFJSpace.s12) {
                    Text(food.emoji)
                        .font(.largeTitle)
                    VStack(alignment: .leading, spacing: OFJSpace.s2) {
                        Text(food.name)
                            .font(.title3.weight(.semibold))
                        Text("Sample food")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Amount") {
                Stepper(value: $servings, in: 0.5...4, step: 0.5) {
                    Text(servingsText)
                        .monospacedDigit()
                        .ofjNumericTextTransition(value: servings)
                }
                .accessibilityIdentifier("onboarding.sample.servings")
            }

            Section("Nutrition") {
                nutrientRow("Calories", value: food.calories * servings, unit: "kcal", color: OFJColor.calories)
                nutrientRow("Protein", value: food.protein * servings, unit: "g", color: OFJColor.journalProtein)
                nutrientRow("Carbs", value: food.carbs * servings, unit: "g", color: OFJColor.journalCarbohydrates)
                nutrientRow("Fat", value: food.fat * servings, unit: "g", color: OFJColor.journalFat)
            }

            Section("Meal") {
                Picker("Meal", selection: $meal) {
                    ForEach(MealType.allCases) { meal in
                        Text(meal.rawValue).tag(meal)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Log Food")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            OnboardingPrimaryButton(title: "Add to \(meal.rawValue)", identifier: "onboarding.sample.add") {
                onAdd(PracticeEntry(food: food, servings: servings, meal: meal))
            }
        }
    }

    private func nutrientRow(_ label: String, value: Double, unit: String, color: Color) -> some View {
        LabeledContent {
            Text("\(Int(value.rounded())) \(unit)")
                .monospacedDigit()
                .ofjNumericTextTransition(value: value)
        } label: {
            Label {
                Text(label)
            } icon: {
                Circle().fill(color).frame(width: 10, height: 10)
            }
        }
    }
}

// MARK: - Targets

private struct FirstLogTargetsView: View {
    @Binding var draft: OnboardingGoalDraft
    let onContinue: () -> Void
    let onSkip: () -> Void

    var body: some View {
        Form {
            Section {
                targetRow("Calories", value: $draft.calories, range: OnboardingGoalDraft.calorieRange,
                          step: OnboardingGoalDraft.calorieStep, unit: "kcal", color: OFJColor.calories)
                targetRow("Protein", value: $draft.protein, range: 30...400, step: 5, unit: "g",
                          color: OFJColor.journalProtein)
                targetRow("Carbs", value: $draft.carbs, range: 30...600, step: 5, unit: "g",
                          color: OFJColor.journalCarbohydrates)
                targetRow("Fat", value: $draft.fat, range: 20...250, step: 5, unit: "g",
                          color: OFJColor.journalFat)
            } footer: {
                Text("Journal rings and calendar colors measure your day against these. Change them any time in Settings.")
            }
        }
        .navigationTitle("Daily Targets")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Skip", action: onSkip)
                    .accessibilityIdentifier("onboarding.targets.skip")
            }
        }
        .safeAreaInset(edge: .bottom) {
            OnboardingPrimaryButton(title: "Continue", identifier: "onboarding.targets.continue", action: onContinue)
        }
    }

    private func targetRow(
        _ label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        unit: String,
        color: Color
    ) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack(spacing: OFJSpace.s8) {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(label)
                Spacer(minLength: OFJSpace.s8)
                Text("\(Int(value.wrappedValue).formatted()) \(unit)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .ofjNumericTextTransition(value: value.wrappedValue)
            }
        }
        .accessibilityIdentifier("onboarding.targets.\(label.lowercased())")
    }
}

// MARK: - Shared day summary

/// Mirrors the Journal's macro summary card for a draft target, without
/// reading or writing stored goals or nutrient slot preferences.
struct OnboardingDaySummary: View {
    let totals: JournalDayTotals
    let goals: OnboardingGoalDraft

    var body: some View {
        VStack(spacing: OFJSpace.s12) {
            HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s4) {
                Text(totals.calories, format: .number.precision(.fractionLength(0)))
                    .font(OFJType.nutritionDisplay)
                    .ofjNumericTextTransition(value: totals.calories)
                Text("/ \(Int(goals.calories).formatted()) kcal")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .ofjNumericTextTransition(value: goals.calories)
                Spacer()
            }
            HStack(alignment: .top, spacing: 0) {
                MacroRingView(value: totals.protein, goal: goals.protein, color: OFJColor.journalProtein,
                              label: "Protein", unit: "g", usesJournalStyle: true)
                Spacer(minLength: OFJSpace.s8)
                MacroRingView(value: totals.carbs, goal: goals.carbs, color: OFJColor.journalCarbohydrates,
                              label: "Carbs", unit: "g", usesJournalStyle: true)
                Spacer(minLength: OFJSpace.s8)
                MacroRingView(value: totals.fat, goal: goals.fat, color: OFJColor.journalFat,
                              label: "Fat", unit: "g", usesJournalStyle: true)
            }
            .padding(.horizontal, OFJSpace.s24)
        }
        .padding(OFJSpace.s16)
        .glassEffect(.regular, in: .rect(cornerRadius: OFJRadius.card))
    }
}

/// Draft daily targets. Nothing is written to `UserGoals` until onboarding
/// finishes, so Back and Skip never change stored goals.
struct OnboardingGoalDraft: Equatable {
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double

    static let calorieRange: ClosedRange<Double> = 1000...5000
    static let calorieStep: Double = 50

    @MainActor
    init(_ goals: UserGoals) {
        calories = goals.dailyCalories
        protein = goals.dailyProtein
        carbs = goals.dailyCarbs
        fat = goals.dailyFat
    }

    init(calories: Double, protein: Double, carbs: Double, fat: Double) {
        self.calories = calories
        self.protein = protein
        self.carbs = carbs
        self.fat = fat
    }

    @MainActor
    func write(to goals: UserGoals) {
        goals.dailyCalories = calories
        goals.dailyProtein = protein
        goals.dailyCarbs = carbs
        goals.dailyFat = fat
    }
}
