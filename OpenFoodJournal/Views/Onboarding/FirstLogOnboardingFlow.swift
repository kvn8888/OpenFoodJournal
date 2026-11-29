// OpenFoodJournal — First Log onboarding (Debug and Preview)
// AGPL-3.0 License
//
// Learn by doing. The person logs one sample food with the Journal's real
// press-and-drag + button, watches the day summary respond, then sets
// targets and the optional connections one at a time. Practice entries live
// only in view state and are never written to the journal.

#if DEBUG || PREVIEW
import SwiftUI

struct FirstLogOnboardingFlow: View {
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
    @State private var reviewedGoals = false
    @State private var savedProviders: Set<AssistantProvider> = []


    var body: some View {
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
                    }
                    .navigationTitle("Assistant")
                    .safeAreaInset(edge: .bottom) {
                        OnboardingPrimaryButton(title: "Start Journaling", identifier: "onboarding.finish", action: finish)
                    }
                }
            }
        }
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .interactiveDismissDisabled()
        .onAppear {
            // Replaying from Settings starts from the person's stored goals.
            guard !goalsLoaded else { return }
            goals = OnboardingGoalDraft(userGoals)
            goalsLoaded = true
        }
    }

    private func finish() {
        if reviewedGoals { goals.write(to: userGoals) }
        withAnimation(OFJMotion.standardFade) {
            hasCompletedOnboarding = true
        }
        dismiss()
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
    var servings: Double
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

    var title: String {
        switch self {
        case .start: "Hold +, then slide to Saved Foods"
        case .scan: "Scan opens the camera"
        case .manual: "Manual starts a blank entry"
        case .containers: "Containers log what you ate from a container"
        case .logged(let meal): "Logged to \(meal.rawValue)"
        }
    }

    var detail: String {
        switch self {
        case .start:
            "Or tap + and choose Saved Foods."
        case .scan:
            "Scan Food, Barcode and Food Label start there. iOS asks for camera access the first time. For practice, choose Saved Foods."
        case .manual:
            "Type a name and nutrition by hand. For practice, choose Saved Foods."
        case .containers:
            "Weigh it before and after to log the difference. For practice, choose Saved Foods."
        case .logged:
            "Your day fills in as you log, toward the targets you set next."
        }
    }

    /// iPad Journal uses the labeled toolbar Add instead of press-and-drag.
    var padTitle: String {
        switch self {
        case .start: "Choose Add, then Saved Foods"
        default: title
        }
    }

    var padDetail: String {
        switch self {
        case .start: "Add is at the top of the screen. With a keyboard, press Shift-Command-F."
        case .logged: "It's selected beside your day. Change its serving and watch the rings respond."
        default: detail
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
    let goals: OnboardingGoalDraft
    let onContinue: () -> Void

    @Environment(MealTimeSettings.self) private var mealTimes
    @State private var entries: [PracticeEntry] = []
    @State private var coach: PracticeCoach = .start
    @State private var showingFoodBank = false
    /// iPad (Design B): the practice entry open beside the day, so the
    /// person tries the same select-then-adjust step the Journal uses.
    @State private var selectedPracticeID: UUID?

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

        // Practice entries live above both layouts, so rotating or resizing
        // between the iPad pairing and the phone layout keeps them.
        OFJPaneLayoutReader { layout, _ in
            if layout.allowsSidePane {
                padPractice(state: state)
            } else {
                phonePractice(state: state)
            }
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
                    selectedPracticeID = entry.id
                    coach = .logged(entry.meal)
                }
            }
        }
    }

    // MARK: iPad pairing

    /// The active step beside a working example of the iPad Journal's
    /// labeled Add control. The toolbar Add menu is the real control.
    private func padPractice(state: OFJColor.JournalCalorieState) -> some View {
        ZStack {
            JournalCalorieBackground(state: state)
                .animation(OFJMotion.standardFade, value: state)
            HStack(alignment: .top, spacing: OFJSpace.s16) {
                ScrollView {
                    VStack(spacing: OFJSpace.s16) {
                        coachCard(isPad: true)
                        addMenuExample
                    }
                    .padding(.vertical, OFJSpace.s8)
                }
                .frame(width: 300)
                ScrollView {
                    VStack(spacing: OFJSpace.s12) {
                        OnboardingDaySummary(totals: totals, goals: goals)
                        if entries.isEmpty {
                            Text("Your practice day is empty. Entries appear here.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 80)
                        }
                        ForEach($entries) { $entry in
                            practiceRow($entry)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.vertical, OFJSpace.s8)
                }
            }
            .padding(.horizontal, OFJSpace.s16)
        }
        .background { JournalAddCommands(onAction: practiceAction) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                JournalAddMenu(onAction: practiceAction)
            }
        }
    }

    private var addMenuExample: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Text("Add on iPad")
                .font(.headline)
            Text("In the Journal, Add sits in the toolbar with these four choices. Try it there, or here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(JournalAddAction.allCases) { action in
                OFJPaneActionButton(title: action.title, systemImage: action.systemImage, tint: action.tint,
                                    shortcut: action.shortcutLabel, identifier: "onboarding.add.\(action.rawValue)") {
                    practiceAction(action)
                }
            }
        }
        .padding(OFJSpace.s16)
        .glassEffect(.regular, in: .rect(cornerRadius: OFJRadius.card))
    }

    private func practiceRow(_ entry: Binding<PracticeEntry>) -> some View {
        let isSelected = selectedPracticeID == entry.wrappedValue.id
        return VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Button {
                withAnimation(OFJMotion.standardSpring) {
                    selectedPracticeID = isSelected ? nil : entry.wrappedValue.id
                }
            } label: {
                PracticeEntryRow(entry: entry.wrappedValue)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            if isSelected {
                Stepper(value: entry.servings, in: 0.5...4, step: 0.5) {
                    Text("Serving: \(entry.wrappedValue.servings.formatted(.number.precision(.fractionLength(0...1)))) \(entry.wrappedValue.food.servingName)")
                        .monospacedDigit()
                }
                .accessibilityIdentifier("onboarding.practice.servings")
                Text("Practice only. Nothing here is saved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(OFJSpace.s12)
        .background {
            RoundedRectangle(cornerRadius: OFJRadius.compactCard, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: OFJRadius.compactCard))
        .animation(OFJMotion.standardSpring, value: entry.wrappedValue.servings)
    }

    private func practiceAction(_ action: JournalAddAction) {
        switch action {
        case .foodBank: showingFoodBank = true
        case .scan: show(.scan)
        case .manual: show(.manual)
        case .containers: show(.containers)
        }
    }

    // MARK: Phone

    private func phonePractice(state: OFJColor.JournalCalorieState) -> some View {
        ZStack(alignment: .bottom) {
            JournalCalorieBackground(state: state)
                .animation(OFJMotion.standardFade, value: state)

            ScrollView {
                VStack(spacing: OFJSpace.s16) {
                    coachCard(isPad: false)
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
                RadialMenuItem(id: "foodbank", label: "Saved Foods", icon: "refrigerator",
                               color: OFJColor.foodBankAction) { showingFoodBank = true },
                RadialMenuItem(id: "containers", label: "Containers", icon: "scalemass",
                               color: OFJColor.containerAction) { show(.containers) },
                RadialMenuItem(id: "manual", label: "Manual", icon: "pencil",
                               color: OFJColor.manualAction) { show(.manual) },
                RadialMenuItem(id: "scan", label: "Scan", icon: "camera.fill",
                               color: OFJColor.scanAction) { show(.scan) },
            ])
        }
    }

    private func coachCard(isPad: Bool) -> some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(alignment: .top, spacing: OFJSpace.s12) {
                Image(systemName: coach.systemImage)
                    .font(.title3)
                    .foregroundStyle(isLogged ? Color.green : Color.accentColor)
                    .frame(width: 28)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: OFJSpace.s4) {
                    Text(isPad ? coach.padTitle : coach.title)
                        .font(.headline)
                    Text(isPad ? coach.padDetail : coach.detail)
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
            .navigationTitle("Saved Foods")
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
#endif
