// OpenFoodJournal — Journal serving inspector (iPad Design B)
// AGPL-3.0 License
//
// Selecting a logged food on iPad opens its serving beside the meal instead
// of a sheet. The unsaved serving lives in `JournalServingDrafts`, which the
// Journal owns above any layout, so the same draft is shown whether the
// editor is a side pane (wide or portrait) or a pushed page with Back
// (compact window) and survives rotation and resizing.

import SwiftUI
import SwiftData

/// Selection plus per-entry unsaved servings for the Journal on iPad.
@Observable
@MainActor
final class JournalServingDrafts {
    var selectedEntryID: UUID?
    /// Compact iPad windows show the editor as a pushed page.
    var isDetailPushed = false
    /// Asks the editor to focus its quantity field when it next appears
    /// (keyboard route, or a field that was focused before a layout change).
    var wantsQuantityFocus = false
    private(set) var drafts: [UUID: ServingDraft] = [:]

    func select(_ entry: NutritionEntry, focusQuantity: Bool = false) {
        if drafts[entry.id] == nil {
            drafts[entry.id] = ServingDraft(entry: entry)
        }
        selectedEntryID = entry.id
        wantsQuantityFocus = focusQuantity
    }

    func clearSelection() {
        selectedEntryID = nil
        isDetailPushed = false
        wantsQuantityFocus = false
    }

    func draft(for id: UUID) -> ServingDraft? { drafts[id] }

    func hasUnsavedChanges(_ id: UUID) -> Bool { drafts[id]?.isDirty == true }

    /// Applies the draft through `NutritionStore`, then starts a clean draft
    /// from the saved values so the editor stays open on the saved row.
    func save(_ entry: NutritionEntry, store: NutritionStore) {
        guard let draft = drafts[entry.id] else { return }
        draft.apply(to: entry)
        store.saveEntry(entry)
        drafts[entry.id] = ServingDraft(entry: entry)
    }

    func revert(_ entry: NutritionEntry) {
        drafts[entry.id] = ServingDraft(entry: entry)
    }

    func forget(_ id: UUID) {
        drafts[id] = nil
        if selectedEntryID == id { clearSelection() }
    }
}

/// An unsaved serving for one logged entry. Values scale through the shared
/// `ServingConverter`, exactly as `EditEntryView` does.
@Observable
@MainActor
final class ServingDraft {
    let entryID: UUID
    let converter: ServingConverter
    let baseMicronutrients: [String: MicronutrientValue]
    let originalQuantity: Double
    let originalUnit: String
    let originalMeal: MealType
    let original: JournalDayTotals

    var quantityText: String
    private(set) var unit: String
    var meal: MealType

    init(entry: NutritionEntry) {
        entryID = entry.id
        let quantity = entry.servingQuantity ?? 1
        let unit = entry.servingUnit ?? "serving"
        originalQuantity = quantity
        originalUnit = unit
        originalMeal = entry.mealType
        baseMicronutrients = entry.micronutrients
        original = JournalDayTotals(entries: [entry])
        converter = ServingConverter(
            calories: entry.calories, protein: entry.protein, carbs: entry.carbs, fat: entry.fat,
            quantity: quantity, unit: unit, serving: entry.serving, mappings: entry.servingMappings
        )
        quantityText = Self.format(quantity)
        self.unit = unit
        meal = entry.mealType
    }

    /// The typed quantity, or the logged one while the field is empty or invalid.
    var quantity: Double {
        guard let value = OFJNumericInput.parse(quantityText), value > 0 else { return originalQuantity }
        return value
    }

    var isQuantityValid: Bool {
        guard let value = OFJNumericInput.parse(quantityText) else { return false }
        return value > 0
    }

    var isDirty: Bool {
        abs(quantity - originalQuantity) > 0.0001 || unit != originalUnit || meal != originalMeal
    }

    var availableUnits: [String] { converter.availableUnits }

    var scaled: JournalDayTotals {
        var totals = JournalDayTotals()
        totals.calories = converter.scaledCalories(quantity: quantity, unit: unit)
        totals.protein = converter.scaledProtein(quantity: quantity, unit: unit)
        totals.carbs = converter.scaledCarbs(quantity: quantity, unit: unit)
        totals.fat = converter.scaledFat(quantity: quantity, unit: unit)
        return totals
    }

    var scaledMicronutrients: [String: MicronutrientValue] {
        converter.scaledMicronutrients(baseMicronutrients, quantity: quantity, unit: unit)
    }

    /// Steps by a half serving (or 10 for gram-like units), never below one step.
    func step(up: Bool) {
        let increment = ["g", "ml", "mL"].contains(unit) ? 10.0 : 0.5
        let next = up ? quantity + increment : max(increment, quantity - increment)
        quantityText = Self.format(next)
    }

    /// Converts the quantity so the represented amount stays the same.
    func setUnit(_ newUnit: String) {
        guard newUnit != unit else { return }
        let oldFactor = converter.factorFor(unit)
        let newFactor = converter.factorFor(newUnit)
        if oldFactor > 0, newFactor > 0 {
            quantityText = Self.format(quantity * newFactor / oldFactor)
        }
        unit = newUnit
    }

    func apply(to entry: NutritionEntry) {
        let values = scaled
        entry.calories = values.calories
        entry.protein = values.protein
        entry.carbs = values.carbs
        entry.fat = values.fat
        entry.micronutrients = scaledMicronutrients
        entry.servingQuantity = quantity
        entry.servingUnit = unit
        entry.mealType = meal
    }

    var servingDescription: String { "\(Self.format(quantity)) \(Self.unitLabel(unit, quantity: quantity))" }
    var originalServingDescription: String {
        "\(Self.format(originalQuantity)) \(Self.unitLabel(originalUnit, quantity: originalQuantity))"
    }

    static func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    static func unitLabel(_ unit: String, quantity: Double) -> String {
        guard unit == "serving" else { return unit }
        return abs(quantity - 1) < 0.0001 ? "serving" : "servings"
    }
}

// MARK: - Inspector

struct ServingInspectorView: View {
    enum Presentation { case pane, pushed }

    @Environment(NutritionStore.self) private var store
    @Environment(UserGoals.self) private var goals
    @Bindable var drafts: JournalServingDrafts
    let entry: NutritionEntry
    @Bindable var draft: ServingDraft
    /// Every entry of the selected day, for meal and day context.
    let dayEntries: [NutritionEntry]
    let presentation: Presentation
    let onOpenFullEditor: (NutritionEntry) -> Void
    let onStep: (Int) -> Void

    @State private var quantityFocused = false
    @State private var showMicros = false
    @State private var confirmDelete = false
    @State private var notice: String?

    var body: some View {
        OFJInspectorPane(identifier: "journal.inspector") {
            VStack(alignment: .leading, spacing: OFJSpace.s16) {
                header
                servingCard
                nutritionCard
                contextCard
                micronutrients
                actions
            }
        } bar: {
            saveBar
        }
        .onAppear {
            if drafts.wantsQuantityFocus {
                drafts.wantsQuantityFocus = false
                quantityFocused = true
            }
        }
        .onChange(of: quantityFocused) { _, focused in
            // Remember focus so a layout change (pane ⇄ pushed page)
            // returns the caret to the same field.
            if presentation == .pane || focused { drafts.wantsQuantityFocus = focused }
        }
        .confirmationDialog("Delete \(entry.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Entry", role: .destructive) {
                drafts.forget(entry.id)
                store.delete(entry)
            }
        } message: {
            Text("This removes it from the journal. This cannot be undone.")
        }
        .alert("Saved Foods", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) { notice = nil }
        } message: {
            Text(notice ?? "")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top, spacing: OFJSpace.s12) {
            JournalEntryFoodImage(entryID: entry.id, savedFoodID: entry.savedFoodID)
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                Label {
                    Text("\(draft.meal.rawValue) · \(entry.timestamp.formatted(date: .omitted, time: .shortened))")
                } icon: {
                    Image(systemName: draft.meal.systemImage)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                if let brand = entry.brand, !brand.isEmpty {
                    Text(brand).font(.caption).foregroundStyle(.secondary)
                }
                Text(entry.name)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
            if presentation == .pane {
                VStack(spacing: OFJSpace.s4) {
                    Button { onStep(-1) } label: { Image(systemName: "chevron.up") }
                        .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                        .accessibilityLabel("Previous entry")
                    Button { onStep(1) } label: { Image(systemName: "chevron.down") }
                        .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                        .accessibilityLabel("Next entry")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .accessibilityIdentifier("journal.inspector.step")
                Button {
                    drafts.clearSelection()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.small)
                .accessibilityLabel("Close serving")
                .accessibilityIdentifier("journal.inspector.close")
            }
        }
    }

    // MARK: Serving

    private var servingCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            Text("Serving")
                .font(.headline)
            HStack(spacing: OFJSpace.s8) {
                stepButton(up: false)
                OFJNumericTextField(
                    placeholder: draft.originalServingDescription,
                    text: $draft.quantityText,
                    isFocused: $quantityFocused,
                    font: .monospacedDigitSystemFont(ofSize: 28, weight: .semibold),
                    textAlignment: .center,
                    minWidth: 72,
                    returnKeyType: .done,
                    onSubmit: { quantityFocused = false },
                    accessibilityIdentifier: "journal.inspector.quantity"
                )
                .frame(height: 52)
                .frame(minWidth: 64, maxWidth: 120)
                .background(.background, in: .rect(cornerRadius: OFJRadius.control))
                .overlay {
                    RoundedRectangle(cornerRadius: OFJRadius.control)
                        .stroke(draft.isQuantityValid ? Color.clear : Color.red, lineWidth: 1.5)
                }
                .accessibilityLabel("Quantity")
                stepButton(up: true)
                unitMenu
            }
            if !draft.isQuantityValid {
                Text("Enter a quantity above zero.")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if draft.isDirty {
                Label("Logged \(draft.originalServingDescription) → now \(draft.servingDescription)",
                      systemImage: "pencil.line")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("journal.inspector.change")
            } else {
                Text("Logged \(draft.originalServingDescription)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Picker("Meal", selection: $draft.meal) {
                ForEach(MealType.allCases) { meal in
                    Text(meal.rawValue).tag(meal)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("journal.inspector.meal")
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    private func stepButton(up: Bool) -> some View {
        Button {
            withAnimation(OFJMotion.quickSpring) { draft.step(up: up) }
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.title3.weight(.semibold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .hoverEffect(.lift)
        .accessibilityLabel(up ? "Increase serving" : "Decrease serving")
        .accessibilityIdentifier(up ? "journal.inspector.increase" : "journal.inspector.decrease")
    }

    private var unitMenu: some View {
        Menu {
            ForEach(draft.availableUnits, id: \.self) { unit in
                Button {
                    draft.setUnit(unit)
                } label: {
                    if unit == draft.unit {
                        Label(unit, systemImage: "checkmark")
                    } else {
                        Text(unit)
                    }
                }
            }
        } label: {
            HStack(spacing: OFJSpace.s4) {
                Text(ServingDraft.unitLabel(draft.unit, quantity: draft.quantity))
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.up.chevron.down").font(.caption2)
            }
            .padding(.horizontal, OFJSpace.s12)
            .frame(minHeight: 44)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .disabled(draft.availableUnits.count < 2)
        .accessibilityLabel("Unit, \(draft.unit)")
    }

    // MARK: Nutrition

    private var nutritionCard: some View {
        let now = draft.scaled
        let was = draft.original
        return VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
                Text(now.calories, format: .number.precision(.fractionLength(0)))
                    .font(OFJType.nutritionDisplay)
                    .ofjNumericTextTransition(value: now.calories)
                Text("kcal").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if draft.isDirty {
                    let delta = now.calories - was.calories
                    Text("\(delta >= 0 ? "+" : "−")\(Int(abs(delta).rounded())) kcal")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, OFJSpace.s8)
                        .padding(.vertical, OFJSpace.s2)
                        .background(.orange.opacity(0.14), in: .capsule)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(Int(now.calories.rounded())) kilocalories in this serving")
            macroRow("Protein", now.protein, was.protein, OFJColor.journalProtein)
            macroRow("Carbs", now.carbs, was.carbs, OFJColor.journalCarbohydrates)
            macroRow("Fat", now.fat, was.fat, OFJColor.journalFat)
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    private func macroRow(_ label: String, _ value: Double, _ previous: Double, _ color: Color) -> some View {
        HStack(spacing: OFJSpace.s8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
            Spacer()
            if draft.isDirty && abs(value - previous) >= 0.5 {
                Text("was \(Int(previous.rounded())) g")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("\(Int(value.rounded())) g")
                .monospacedDigit()
                .fontWeight(.semibold)
                .ofjNumericTextTransition(value: value)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(draft.isDirty && abs(value - previous) >= 0.5
            ? "\(Int(value.rounded())) grams, was \(Int(previous.rounded())) grams"
            : "\(Int(value.rounded())) grams")
    }

    // MARK: Meal and day context

    /// The point of editing beside the meal: what this change does to the
    /// meal subtotal and the day's protein before saving.
    private var contextCard: some View {
        let delta = JournalDayTotals.difference(draft.scaled, draft.original)
        let mealEntries = dayEntries.filter { $0.mealType == draft.originalMeal }
        let mealBefore = JournalDayTotals(entries: mealEntries)
        let dayBefore = JournalDayTotals(entries: dayEntries)
        let mealAfter = draft.meal == draft.originalMeal ? mealBefore.adding(delta) : mealBefore.adding(JournalDayTotals.negated(draft.original))
        let dayAfter = dayBefore.adding(delta)
        return VStack(alignment: .leading, spacing: OFJSpace.s12) {
            Text("In context")
                .font(.headline)
            contextRow(title: "\(draft.originalMeal.rawValue) subtotal", before: mealBefore.calories,
                       after: mealAfter.calories, unit: "kcal", goal: nil)
            contextRow(title: "Day calories", before: dayBefore.calories, after: dayAfter.calories,
                       unit: "kcal", goal: goals.dailyCalories)
            contextRow(title: "Day protein", before: dayBefore.protein, after: dayAfter.protein,
                       unit: "g", goal: goals.dailyProtein)
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.inspector.context")
    }

    private func contextRow(title: String, before: Double, after: Double, unit: String, goal: Double?) -> some View {
        let changed = abs(after - before) >= 0.5
        let goalText = goal.map { " of \(Int($0.rounded()).formatted())" } ?? ""
        return HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            if changed {
                Text("\(Int(before.rounded()).formatted()) →")
                    .foregroundStyle(.secondary)
            }
            Text("\(Int(after.rounded()).formatted())\(goalText) \(unit)")
                .fontWeight(changed ? .semibold : .regular)
                .ofjNumericTextTransition(value: after)
        }
        .font(.subheadline)
        .monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(changed
            ? "\(Int(after.rounded()))\(goalText) \(unit == "g" ? "grams" : "kilocalories") after this change, \(Int(before.rounded())) now"
            : "\(Int(after.rounded()))\(goalText) \(unit == "g" ? "grams" : "kilocalories")")
    }

    @ViewBuilder
    private var micronutrients: some View {
        let micros = draft.scaledMicronutrients
        if !micros.isEmpty {
            DisclosureGroup("Micronutrients (\(micros.count))", isExpanded: $showMicros) {
                VStack(spacing: OFJSpace.s8) {
                    ForEach(micros.keys.sorted(), id: \.self) { key in
                        if let value = micros[key] {
                            HStack {
                                Text(KnownMicronutrients.nutrient(forID: key)?.name ?? key)
                                Spacer()
                                Text("\(value.value.formatted(.number.precision(.fractionLength(0...1)))) \(value.unit)")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                    }
                }
                .padding(.top, OFJSpace.s8)
            }
            .padding(OFJSpace.s16)
            .background(.background, in: .rect(cornerRadius: OFJRadius.card))
        }
    }

    // MARK: Row actions (kept beside the selection, like an expanded row)

    private var actions: some View {
        VStack(spacing: OFJSpace.s8) {
            OFJPaneActionButton(title: "Add to Saved Foods", systemImage: "tray.and.arrow.down",
                                tint: .green, identifier: "journal.inspector.save-food") {
                switch store.saveJournalEntryToFoodBank(entry) {
                case .saved(let food): notice = "Added \(food.name) to Saved Foods. The journal entry is unchanged."
                case .alreadySaved(let food): notice = "\(food.name) is already saved. No duplicate was created."
                case .failed: notice = "Could not save this food. Please try again."
                }
            }
            OFJPaneActionButton(title: "Date, time and unit mappings…", systemImage: "slider.horizontal.3",
                                identifier: "journal.inspector.more") {
                onOpenFullEditor(entry)
            }
            .disabled(draft.isDirty)
            OFJPaneActionButton(title: "Delete Entry", systemImage: "trash", tint: .red,
                                identifier: "journal.inspector.delete") {
                confirmDelete = true
            }
        }
    }

    private var saveBar: some View {
        HStack(spacing: OFJSpace.s12) {
            Button("Revert") {
                withAnimation(OFJMotion.standardSpring) { drafts.revert(entry) }
            }
            .keyboardShortcut(.cancelAction)
            .disabled(!draft.isDirty)
            .accessibilityIdentifier("journal.inspector.revert")
            Spacer()
            Button {
                quantityFocused = false
                withAnimation(OFJMotion.standardSpring) { drafts.save(entry, store: store) }
            } label: {
                Text("Save Serving")
                    .font(.headline)
                    .padding(.horizontal, OFJSpace.s8)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!draft.isDirty || !draft.isQuantityValid)
            .accessibilityIdentifier("journal.inspector.save")
            .accessibilityHint("Saves the new serving to this entry. Command S.")
        }
        .padding(.horizontal, OFJSpace.s20)
        .padding(.vertical, OFJSpace.s12)
        .background(.bar)
    }
}

/// Wide-window empty state: Journal never requires a selection. The pane
/// offers the Journal's own Add actions with their keyboard shortcuts.
struct JournalInspectorEmptyState: View {
    let hasEntries: Bool
    let onAction: (JournalAddAction) -> Void

    var body: some View {
        OFJInspectorPane(identifier: "journal.inspector.empty") {
            VStack(alignment: .leading, spacing: OFJSpace.s16) {
                VStack(alignment: .leading, spacing: OFJSpace.s6) {
                    Image(systemName: "hand.point.up.left")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                    Text(hasEntries ? "Select a food to change its serving" : "Nothing logged on this day")
                        .font(.title3.weight(.semibold))
                    Text(hasEntries
                         ? "Its serving, nutrition and effect on the meal open here, beside the list."
                         : "Add a meal. It will appear in the list, ready to adjust here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Text("Add")
                    .font(.headline)
                    .padding(.top, OFJSpace.s8)
                ForEach(JournalAddAction.allCases) { action in
                    OFJPaneActionButton(title: action.title, systemImage: action.systemImage, tint: action.tint,
                                        shortcut: action.shortcutLabel, identifier: "journal.inspector.add.\(action.rawValue)") {
                        onAction(action)
                    }
                }
            }
        }
    }
}

/// The four Journal Add destinations shared by the radial button, the iPad
/// toolbar Add menu, the empty pane and the First Log practice.
enum JournalAddAction: String, CaseIterable, Identifiable {
    case scan, manual, containers, foodBank

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scan: "Scan"
        case .manual: "Manual"
        case .containers: "Containers"
        case .foodBank: "Saved Foods"
        }
    }

    var systemImage: String {
        switch self {
        case .scan: "camera.fill"
        case .manual: "pencil"
        case .containers: "scalemass"
        case .foodBank: "refrigerator"
        }
    }

    var tint: Color {
        switch self {
        case .scan: OFJColor.scanAction
        case .manual: OFJColor.manualAction
        case .containers: OFJColor.containerAction
        case .foodBank: OFJColor.foodBankAction
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .scan: KeyboardShortcut("n", modifiers: [.command, .shift])
        case .manual: KeyboardShortcut("n", modifiers: .command)
        case .containers: nil
        case .foodBank: KeyboardShortcut("f", modifiers: [.command, .shift])
        }
    }

    var shortcutLabel: String? {
        switch self {
        case .scan: "⇧⌘N"
        case .manual: "⌘N"
        case .containers: nil
        case .foodBank: "⇧⌘F"
        }
    }
}

/// Labeled toolbar Add menu with discoverable keyboard shortcuts (iPad).
struct JournalAddMenu: View {
    let onAction: (JournalAddAction) -> Void

    var body: some View {
        Menu {
            ForEach(JournalAddAction.allCases) { action in
                // Shortcuts are registered by `JournalAddCommands`, which stays
                // in the hierarchy; menu content only exists while open.
                Button { onAction(action) } label: {
                    Label(action.title, systemImage: action.systemImage)
                }
                .accessibilityIdentifier("journal.addMenu.\(action.rawValue)")
            }
        } label: {
            // A visible word, not just "+": the iPad Add is a labeled control.
            HStack(spacing: OFJSpace.s4) {
                Image(systemName: "plus")
                Text("Add")
            }
            .fontWeight(.semibold)
        }
        .accessibilityLabel("Add")
        .accessibilityIdentifier("journal.addMenu")
    }
}

/// Always-present, invisible buttons that own the Add shortcuts so ⌘N,
/// ⇧⌘N and ⇧⌘F work (and appear in the ⌘-hold shortcut list) whether or not
/// the Add menu is open.
struct JournalAddCommands: View {
    let onAction: (JournalAddAction) -> Void

    var body: some View {
        ZStack {
            ForEach(JournalAddAction.allCases) { action in
                if let shortcut = action.shortcut {
                    Button("Add \(action.title)") { onAction(action) }
                        .keyboardShortcut(shortcut)
                }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

extension JournalDayTotals {
    func adding(_ other: JournalDayTotals) -> JournalDayTotals {
        var result = self
        result.calories += other.calories
        result.protein += other.protein
        result.carbs += other.carbs
        result.fat += other.fat
        return result
    }

    static func difference(_ lhs: JournalDayTotals, _ rhs: JournalDayTotals) -> JournalDayTotals {
        lhs.adding(negated(rhs))
    }

    static func negated(_ value: JournalDayTotals) -> JournalDayTotals {
        var result = JournalDayTotals()
        result.calories = -value.calories
        result.protein = -value.protein
        result.carbs = -value.carbs
        result.fat = -value.fat
        return result
    }
}
