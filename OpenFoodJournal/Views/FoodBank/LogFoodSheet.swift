// OpenFoodJournal — LogFoodSheet
// Presented when the user taps a saved food in the Food Bank.
// Shows the food's nutrition details and lets the user pick a meal type,
// then logs it to today's journal with one tap.
// AGPL-3.0 License

import SwiftUI
import SwiftData
import UIKit

struct LogFoodSheet: View {
    // ── Environment ───────────────────────────────────────────────
    @Environment(\.dismiss) private var dismiss
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(UserGoals.self) private var goals
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.ofjAccentTheme) private var accentTheme
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useGeneratedIconImages = false

    // ── Input: the saved food to potentially log ──────────────────
    let food: SavedFood
    /// The date to log this food to (passed from DailyLogView's selected date)
    @State private var entryDate: Date
    @State private var selectedMealType: MealType?
    @State private var didApplyLastUsedServing = false
    @State private var expanded = false
    @State private var fullIcon: UIImage?
    @State private var showDatePicker = false
    @Namespace private var headerGeometry
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // Quantity of this food the user wants to log (in the selected unit)
    @State private var quantity: Double
    // Text backing for the quantity field — avoids cursor-jump with direct Double binding
    @State private var quantityText: String
    @State private var quantityIsFocused = false
    // The unit the user has selected for this log (may differ from the food's stored unit)
    @State private var selectedUnit: String
    // Controls the nested Edit Food sheet
    @State private var showEditFood = false
    @State private var showAddMapping = false
    // Editable micronutrient values — initialized from the food template, can be
    // adjusted by the user before logging. Scaling is applied at log time.
    @State private var editedMicros: [String: MicronutrientValue]

    private var converter: ServingConverter { ServingConverter(food: food) }

    init(
        food: SavedFood,
        logDate: Date = AppPresentationDate.now,
        initialQuantity: Double? = nil,
        initialUnit: String? = nil
    ) {
        self.food = food
        let clock = Calendar.current.dateComponents([.hour, .minute, .second], from: AppPresentationDate.now)
        _entryDate = State(initialValue: Calendar.current.date(bySettingHour: clock.hour ?? 0,
            minute: clock.minute ?? 0, second: clock.second ?? 0, of: logDate) ?? logDate)
        let templateQuantity = food.servingQuantity ?? 1.0
        let templateUnit = food.servingUnit ?? "serving"
        let suggestedQuantity = initialQuantity.flatMap { $0 > 0 ? $0 : nil }
        let qty = suggestedQuantity ?? templateQuantity
        let unit = initialUnit?.isEmpty == false ? initialUnit! : templateUnit
        _quantity = State(initialValue: qty)
        _quantityText = State(initialValue: qty.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", qty) : String(format: "%.2f", qty))
        _selectedUnit = State(initialValue: unit)
        _didApplyLastUsedServing = State(initialValue: suggestedQuantity != nil && initialUnit?.isEmpty == false)
        _editedMicros = State(initialValue: food.micronutrients)
    }

    // MARK: - Serving computed helpers (delegated to ServingConverter)

    private var availableUnits: [String] { LogFoodPresentation.orderedUnits(converter.availableUnits, baseUnit: converter.baseUnit) }
    private var unitFactor: Double { converter.factorFor(selectedUnit) }
    private var scaledCalories: Double { converter.scaledCalories(quantity: quantity, unit: selectedUnit) }
    private var scaledProtein: Double { converter.scaledProtein(quantity: quantity, unit: selectedUnit) }
    private var scaledCarbs: Double { converter.scaledCarbs(quantity: quantity, unit: selectedUnit) }
    private var scaledFat: Double { converter.scaledFat(quantity: quantity, unit: selectedUnit) }
    private var micronutrientScaleFactor: Double {
        max((quantity / unitFactor) / converter.baseQuantity, 0.000_001)
    }
    private var scaledMicronutrients: [String: MicronutrientValue] {
        converter.scaledMicronutrients(
            editedMicros,
            quantity: quantity,
            unit: selectedUnit
        )
    }
    private var canvasColor: Color {
        OFJColor.logFoodCanvas(for: accentTheme, colorScheme: colorScheme)
    }
    private var cardColor: Color {
        OFJColor.logFoodCard(for: accentTheme, colorScheme: colorScheme)
    }
    private var currentDayCalories: Double {
        _ = nutritionStore.changeCount
        return nutritionStore.fetchLog(for: entryDate)?.totalCalories ?? 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: OFJSpace.s16) {
                    headerSection
                    nutritionSection
                    servingSection
                    mealPicker
                }
                .background(alignment: .topLeading) {
                    let art = foodArt(size: expanded ? 236 : 62)
                    art.background {
                        art.blur(radius: 70).opacity(expanded ? 0.55 : 0)
                    }
                    .matchedGeometryEffect(id: "icon", in: headerGeometry, properties: .position,
                                           anchor: .topLeading, isSource: false)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
                .padding(.horizontal, OFJSpace.s16)
                .padding(.top, OFJSpace.s12)
                .padding(.bottom, OFJSpace.s24)
            }
            .background(canvasColor.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Log food")
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                logButton
                    .padding(.horizontal, OFJSpace.s16)
                    .padding(.top, OFJSpace.s12)
                    .padding(.bottom, OFJSpace.s8)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Label("Cancel", systemImage: "xmark") }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        showEditFood = true
                    } label: {
                        Label("Edit", systemImage: "pencil").labelStyle(.iconOnly)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder),
                            to: nil, from: nil, for: nil
                        )
                    }
                }
            }
            // Nested sheet for editing the food's name, brand, and macros
            .sheet(isPresented: $showEditFood, onDismiss: {
                guard food.modelContext != nil, !food.isDeleted else { dismiss(); return }
                if !availableUnits.contains(selectedUnit) { selectUnit(converter.baseUnit) }
                editedMicros = food.micronutrients
            }) {
                if food.kind == .calculator {
                    NutritionCalculatorEditorView(calculator: food)
                } else if food.kind == .composite {
                    CompositeFoodBuilderView(food: food)
                } else {
                    EditFoodSheet(food: food)
                }
            }
            .task(id: expandedIconKey) {
                fullIcon = nil
                guard expandedIconKey != nil,
                      let data = try? await nutritionStore.iconStore?.iconOriginal(for: food),
                      !Task.isCancelled, let image = UIImage(data: data) else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { fullIcon = image }
            }
            .onAppear {
                applyLastUsedServingIfNeeded()
            }
        }
        .disabled(showAddMapping)
        .accessibilityHidden(showAddMapping)
        .overlay {
            if showAddMapping {
                LogFoodMappingAlert(foodName: food.name, source: mappingSource, weightOnly: needsWeight,
                                    existingUnits: availableUnits, cancel: { showAddMapping = false }) { mapping in
                    let selection = LogFoodPresentation.addUnit(mapping, to: food, store: nutritionStore,
                                                                quantity: quantity, unit: selectedUnit)
                    selectedUnit = selection.unit
                    quantity = selection.quantity
                    quantityText = formattedQuantity(quantity)
                    showAddMapping = false
                }
            }
        }
        .tint(accentTheme.accentColor)
    }

    // MARK: - Header

    private var headerSection: some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.15)) { expanded.toggle() }
        } label: {
            // Only the invisible layout guides switch. Keep one title and one icon on
            // screen throughout the spring, including when a tap reverses it.
            ZStack(alignment: .topLeading) {
                if expanded {
                    VStack(spacing: 8) {
                        headerText(layoutGuide: true)
                        Color.clear.frame(width: 236, height: 68)
                            .matchedGeometryEffect(id: "icon", in: headerGeometry, properties: .position,
                                                   anchor: .topLeading)
                    }
                    .frame(maxWidth: .infinity)
                    .transition(.identity)
                } else {
                    HStack(spacing: 12) {
                        Color.clear.frame(width: 62, height: 62)
                            .matchedGeometryEffect(id: "icon", in: headerGeometry, properties: .position,
                                                   anchor: .topLeading)
                        VStack(alignment: .leading, spacing: 3) { headerText(layoutGuide: true) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.identity)
                }
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) { headerText(layoutGuide: false) }
                    .padding(.trailing, expanded ? 0 : 74)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show smaller food image" : "Show larger food image")
        .accessibilityValue([food.name, food.brand].compactMap { $0 }.joined(separator: ", "))
    }

    @ViewBuilder private func headerText(layoutGuide: Bool) -> some View {
        Text(food.name)
            .font(expanded ? .system(size: 28, weight: .bold) : .headline)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(expanded ? .center : .leading)
            .matchedGeometryEffect(id: "name", in: headerGeometry, properties: .position, isSource: layoutGuide)
            .opacity(layoutGuide ? 0 : 1)
        if let brand = food.brand?.trimmingCharacters(in: .whitespacesAndNewlines), !brand.isEmpty {
            Text(brand)
                .font(expanded ? .system(size: 16, weight: .medium) : .caption)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(.secondary)
                .matchedGeometryEffect(id: "brand", in: headerGeometry, properties: .position, isSource: layoutGuide)
                .opacity(layoutGuide ? 0 : 1)
        }
    }

    // No remote request or generation for legacy thumbnail-only foods.
    private var expandedIconKey: Data? {
        guard expanded, useGeneratedIconImages || food.normalizedEmoji == nil else { return nil }
        return food.iconReferenceData ?? food.iconGenerationID.map { Data($0.uuidString.utf8) }
    }

    private func foodArt(size: CGFloat) -> some View {
        LogFoodHeaderIcon(food: food, size: size, expanded: expanded, useGenerated: useGeneratedIconImages,
                          fullIcon: expanded ? fullIcon : nil)
    }

    // MARK: - Nutrition

    private var nutritionSection: some View {
        LogFoodNutritionCard(
            calories: scaledCalories,
            fat: scaledFat,
            carbs: scaledCarbs,
            protein: scaledProtein,
            currentDayCalories: currentDayCalories,
            dailyGoal: goals.dailyCalories,
            accentColor: accentTheme.accentColor,
            cardColor: cardColor
        ) { micronutrientSection }
    }

    // MARK: - Micronutrients

    private var micronutrientSection: some View {
        let recorded = LogFoodPresentation.orderedMicronutrientKeys(Array(editedMicros.keys))
        let ids = Set(recorded.map { KnownMicronutrients.find($0)?.id ?? $0 })
        let missing = KnownMicronutrients.all.filter { !ids.contains($0.id) }
        return DisclosureGroup {
            ForEach(recorded, id: \.self) { key in
                if let base = editedMicros[key], let scaled = scaledMicronutrients[key] {
                    let nutrient = KnownMicronutrients.find(key)
                    EditableMicroRow(name: nutrient?.name ?? key, value: scaled.value, unit: base.unit,
                        dailyValue: nutrient.flatMap {
                            NutritionAnalytics.convert(goals.target(for: $0), from: NutritionAnalytics.normalizedUnit($0.unit),
                                                       to: NutritionAnalytics.normalizedUnit(base.unit))
                        }, accentColor: accentTheme.accentColor) { value in
                            editedMicros[key] = MicronutrientValue(value: value / micronutrientScaleFactor, unit: base.unit)
                        }
                }
            }
            if !missing.isEmpty {
                DisclosureGroup("\(missing.count) not recorded") {
                    ForEach(missing) { nutrient in
                        HStack { Text(nutrient.name); Spacer(); Text("—") }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(nutrient.name), not recorded")
                    }
                }
                .foregroundStyle(.secondary)
            }
        } label: {
            HStack {
                Text("Micronutrients")
                Spacer()
                Text("\(recorded.count) recorded").foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
        }
        .font(.subheadline)
        .tint(.secondary)
    }

    private var mealTypeForLog: MealType { selectedMealType ?? mealTimeSettings.mealType(for: entryDate) }

    private var mealPicker: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("Meal", selection: Binding(get: { mealTypeForLog }, set: { selectedMealType = $0 })) {
                    ForEach(MealType.allCases) { meal in Text(meal.rawValue.capitalized).tag(meal) }
                }
            } label: {
                detailRow("Meal", value: mealTypeForLog.rawValue.capitalized)
            }
            Divider()
            Button { showDatePicker.toggle() } label: {
                detailRow("Date", value: dateLabel)
            }
            .accessibilityValue(entryDate.formatted(date: .complete, time: .shortened))
            .popover(isPresented: $showDatePicker) {
                DatePicker("Log date and time", selection: $entryDate)
                    .datePickerStyle(.graphical)
                    .padding()
                    .presentationCompactAdaptation(.popover)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16)
        .logFoodCard(color: cardColor)
    }

    private var dateLabel: String {
        let date = Calendar.current.isDate(entryDate, inSameDayAs: AppPresentationDate.now)
            ? "Today" : entryDate.formatted(date: .abbreviated, time: .omitted)
        return "\(date) at \(entryDate.formatted(date: .omitted, time: .shortened))"
    }

    private func detailRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: - Log Button

    private var logButton: some View {
        Button(action: logFood) {
            Text(
                "Add to \(mealTypeForLog.rawValue.capitalized) · "
                    + "\(Int(scaledCalories.rounded())) kcal"
            )
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, OFJSpace.s6)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.extraLarge)
        .tint(accentTheme.accentColor)
        .disabled(quantity <= 0)
        .accessibilityHint("Logs this amount to the selected meal")
    }

    private func logFood() {
        let entry = food.toNutritionEntry(mealType: mealTypeForLog)
        entry.calories = scaledCalories
        entry.protein = scaledProtein
        entry.carbs = scaledCarbs
        entry.fat = scaledFat
        entry.micronutrients = scaledMicronutrients
        // Persist the user's display unit as the new baseline for future edits
        // and repeat logs; NutritionStore retains the linked Food Bank ID.
        entry.servingQuantity = quantity
        entry.servingUnit = selectedUnit
        entry.timestamp = entryDate
        if nutritionStore.log(entry, to: entryDate) { dismiss() }
    }

    private var servingSection: some View {
        HStack(spacing: OFJSpace.s16) {
            HStack(spacing: 0) {
                quantityAdjustmentButton(
                    systemImage: "minus",
                    accessibilityLabel: "Decrease quantity",
                    action: decrementQuantity
                )

                OFJNumericTextField(
                    placeholder: "Amount",
                    text: $quantityText,
                    isFocused: $quantityIsFocused,
                    font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .title2).pointSize, weight: .bold),
                    textAlignment: .center,
                    textColor: quantityIsFocused ? .label : .clear,
                    minWidth: 62
                )
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 62)
                    .overlay {
                        if !quantityIsFocused {
                            Text(quantityText)
                                .font(.title2.weight(.bold).monospacedDigit())
                                .ofjNumericTextTransition(value: quantity)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: quantityText) { _, newValue in
                        if let value = OFJNumericInput.parse(newValue), value > 0 {
                            quantity = value
                        }
                    }

                quantityAdjustmentButton(
                    systemImage: "plus",
                    accessibilityLabel: "Increase quantity",
                    action: incrementQuantity
                )
            }
            .frame(height: 56)
            .overlay {
                RoundedRectangle(cornerRadius: OFJRadius.control)
                    .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
            }

            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 3) {
                Menu {
                    ForEach(standardUnits, id: \.self) { unit in unitChoice(unit, mapped: false) }
                    let mapped = availableUnits.filter { !standardUnits.contains($0) }
                    if !mapped.isEmpty {
                        Section {
                            ForEach(mapped, id: \.self) { unit in unitChoice(unit, mapped: true) }
                        }
                    }
                    Divider()
                    Button { showAddMapping = true } label: {
                        Label(needsWeight ? "Add a weight unit…" : "Add Unit", systemImage: "plus")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(LogFoodPresentation.unitLabel(selectedUnit, quantity: quantity))
                        Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("log-food.unit-menu")
                .accessibilityValue(selectedUnit)
                if let quantityTotalText {
                    Text(quantityTotalText).font(.caption).foregroundStyle(.secondary)
                        .ofjNumericTextTransition(value: quantity)
                }
            }
        }
        .padding(16)
        .logFoodCard(color: cardColor)
    }

    private var standardUnits: [String] {
        let unit = converter.baseUnit
        let dimension = ServingSize.volumeUnits.contains(unit) ? ServingSize.volumeUnits
            : ServingSize.massUnits.contains(unit) ? ServingSize.massUnits : (food.serving?.availableUnits ?? [])
        return [unit] + dimension.filter { $0 != unit && availableUnits.contains($0) }
    }

    private var needsWeight: Bool { availableUnits.contains("cup") && !availableUnits.contains("g") }
    private var mappingSource: String { availableUnits.contains("cup") ? "cup" : converter.baseUnit }

    private func unitChoice(_ unit: String, mapped: Bool) -> some View {
        Button { selectUnit(unit) } label: {
            let title = unit == "cup" || unit == "serving" ? LogFoodPresentation.unitPickerLabel(unit) : unit
            if selectedUnit == unit { Label(title, systemImage: "checkmark") } else { Text(title) }
            if mapped {
                let factor = converter.factorFor(unit) / converter.factorFor(mappingSource)
                Text("1 \(mappingSource) = \(factor.formatted(.number.precision(.fractionLength(0...1)))) \(unit)")
            }
        }
    }

    private func quantityAdjustmentButton(
        systemImage: String,
        accessibilityLabel: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                // The symbol remains visually compact while the button owns a
                // consistent full-height column. This makes the entire area
                // beside the amount field tappable, not just the glyph.
                .frame(width: 52)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .frame(maxHeight: .infinity)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(accessibilityLabel)
    }

    private func selectUnit(_ newUnit: String) {
        guard selectedUnit != newUnit else { return }
        let converted = LogFoodPresentation.convertedQuantity(
            quantity,
            from: selectedUnit,
            to: newUnit,
            using: converter
        )
        selectedUnit = newUnit
        quantity = converted
        quantityText = formattedQuantity(converted)
    }

    private func incrementQuantity() {
        quantity = LogFoodPresentation.incrementedQuantity(
            quantity,
            unit: selectedUnit
        )
        quantityText = formattedQuantity(quantity)
    }

    private func decrementQuantity() {
        quantity = LogFoodPresentation.decrementedQuantity(
            quantity,
            unit: selectedUnit
        )
        quantityText = formattedQuantity(quantity)
    }

    private var quantityTotalText: String? {
        guard selectedUnit.caseInsensitiveCompare("g") != .orderedSame else { return nil }
        if let grams = LogFoodPresentation.convertedAmount(
            quantity,
            from: selectedUnit,
            to: "g",
            using: converter
        ) {
            return "\(formattedQuantity(grams)) g total"
        }

        guard selectedUnit.caseInsensitiveCompare(converter.baseUnit) != .orderedSame else { return nil }
        let baseAmount = LogFoodPresentation.convertedQuantity(
            quantity,
            from: selectedUnit,
            to: converter.baseUnit,
            using: converter
        )
        return "\(formattedQuantity(baseAmount)) "
            + "\(LogFoodPresentation.unitLabel(converter.baseUnit, quantity: baseAmount)) total"
    }

    /// Repeated logs should open exactly where the user left off. If mappings
    /// changed and the old unit is no longer valid, preserve the template
    /// quantity and unit rather than applying a partially compatible default.
    private func applyLastUsedServingIfNeeded() {
        guard !didApplyLastUsedServing else { return }
        didApplyLastUsedServing = true
        guard let last = nutritionStore.lastUsedServing(for: food),
              availableUnits.contains(last.unit) else {
            return
        }

        quantity = last.quantity
        quantityText = formattedQuantity(last.quantity)
        if selectedUnit != last.unit {
            selectedUnit = last.unit
        }
    }

    private func formattedQuantity(_ value: Double) -> String {
        value.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", value)
            : String(format: "%.2f", value)
    }

}

/// Pure presentation rules for the Log Food surface. Keeping unit ordering,
/// pluralization, conversion, and progress math outside SwiftUI makes the
/// visual layer deterministic and independently testable.
enum LogFoodPresentation {
    private static let preferredMicronutrientOrder = [
        "saturated_fat",
        "sodium",
        "calcium",
        "vitamin_a",
        "iron",
        "potassium",
        "fiber",
        "cholesterol",
        "added_sugars",
    ]

    static func orderedUnits(_ units: [String], baseUnit: String) -> [String] {
        let preferred = [
            baseUnit,
            "serving",
            "cup",
            "g",
            "mL",
            "tbsp",
            "tsp",
            "oz",
            "kg",
            "lb",
        ]
        let unique = Array(Set(units))
        return unique.sorted { lhs, rhs in
            let leftIndex = preferred.firstIndex(of: lhs) ?? Int.max
            let rightIndex = preferred.firstIndex(of: rhs) ?? Int.max
            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
    }

    static func unitPickerLabel(_ unit: String) -> String {
        switch unit.lowercased() {
        case "g": "grams"
        case "ml": "mL"
        case "oz": "ounces"
        case "kg": "kilograms"
        case "lb": "pounds"
        case "serving": "servings"
        case "cup": "cups"
        default: unit
        }
    }

    static func unitLabel(_ unit: String, quantity: Double) -> String {
        guard abs(quantity - 1) > 0.000_1 else {
            return switch unit.lowercased() {
            case "g": "g"
            case "ml": "mL"
            case "oz": "oz"
            case "kg": "kg"
            case "lb": "lb"
            default: unit
            }
        }
        return unitPickerLabel(unit)
    }

    static func quantityStep(for unit: String) -> Double {
        switch unit.lowercased() {
        case "cup": 0.25
        case "tbsp", "tsp", "serving", "slice", "piece", "item": 1
        case "kg", "lb": 0.1
        default: 1
        }
    }

    static func addUnit(_ mapping: ServingMapping, to food: SavedFood, store: NutritionStore,
                        quantity: Double, unit: String) -> (unit: String, quantity: Double) {
        store.addMapping(mapping, to: food)
        let converted = convertedQuantity(quantity, from: unit, to: mapping.to.unit, using: ServingConverter(food: food))
        return (mapping.to.unit, converted)
    }

    static func roundedQuantity(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    static func incrementedQuantity(_ quantity: Double, unit: String) -> Double {
        roundedQuantity(quantity + quantityStep(for: unit))
    }

    static func decrementedQuantity(_ quantity: Double, unit: String) -> Double {
        roundedQuantity(max(0, quantity - quantityStep(for: unit)))
    }

    static func convertedQuantity(
        _ quantity: Double,
        from sourceUnit: String,
        to targetUnit: String,
        using converter: ServingConverter
    ) -> Double {
        let sourceFactor = converter.factorFor(sourceUnit)
        let targetFactor = converter.factorFor(targetUnit)
        guard sourceFactor > 0, targetFactor > 0 else { return quantity }
        return roundedQuantity(quantity / sourceFactor * targetFactor)
    }

    static func convertedAmount(
        _ quantity: Double,
        from sourceUnit: String,
        to targetUnit: String,
        using converter: ServingConverter
    ) -> Double? {
        guard converter.availableUnits.contains(targetUnit) else { return nil }
        return convertedQuantity(
            quantity,
            from: sourceUnit,
            to: targetUnit,
            using: converter
        )
    }

    static func calorieShare(
        grams: Double,
        caloriesPerGram: Double,
        totalCalories: Double
    ) -> Double {
        guard totalCalories > 0 else { return 0 }
        return max(0, min((grams * caloriesPerGram) / totalCalories, 1))
    }

    static func orderedMicronutrientKeys(_ keys: [String]) -> [String] {
        keys.sorted { lhs, rhs in
            let leftID = KnownMicronutrients.find(lhs)?.id ?? lhs
            let rightID = KnownMicronutrients.find(rhs)?.id ?? rhs
            let leftIndex = preferredMicronutrientOrder.firstIndex(of: leftID) ?? Int.max
            let rightIndex = preferredMicronutrientOrder.firstIndex(of: rightID) ?? Int.max
            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }
            let leftName = KnownMicronutrients.find(lhs)?.name ?? lhs
            let rightName = KnownMicronutrients.find(rhs)?.name ?? rhs
            return leftName.localizedCaseInsensitiveCompare(rightName) == .orderedAscending
        }
    }
}

private struct LogFoodCardModifier: ViewModifier {
    let color: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: OFJRadius.card)
        let wash = scheme == .dark ? color : Color.white
        content.background {
            ZStack {
                if opaque || contrast == .increased {
                    color
                } else {
                    Rectangle().fill(.thinMaterial)
                        .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom))
                    Rectangle().fill(.ultraThinMaterial)
                        .mask(LinearGradient(colors: [.clear, .white], startPoint: .top, endPoint: .bottom))
                    LinearGradient(colors: [wash.opacity(0.28), wash.opacity(0.66)], startPoint: .top, endPoint: .bottom)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(scheme == .dark ? 0.14 : 0.75)) }
            .shadow(color: .brown.opacity(0.06), radius: 30, y: 10)
        }
    }
}

private extension View {
    func logFoodCard(color: Color) -> some View {
        modifier(LogFoodCardModifier(color: color))
    }
}

private struct LogFoodNutritionCard<Micros: View>: View {
    let calories: Double
    let fat: Double
    let carbs: Double
    let protein: Double
    let currentDayCalories: Double
    let dailyGoal: Double
    let accentColor: Color
    let cardColor: Color

    @ViewBuilder var micronutrients: () -> Micros
    @State private var showAdded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s16) {
            HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
                Text(calories.formatted(.number.precision(.fractionLength(0))))
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .ofjNumericTextTransition(value: calories)
                Text("kcal")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(daySummary)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .monospacedDigit()
                    .ofjNumericTextTransition(value: currentDayCalories + calories)
            }
            dayProgress
            macroRow(name: "Protein", value: protein, caloriesPerGram: 4)
            macroRow(name: "Carbs", value: carbs, caloriesPerGram: 4)
            macroRow(name: "Fat", value: fat, caloriesPerGram: 9)
            Divider()
            micronutrients()
        }
        .padding(OFJSpace.s16)
        .logFoodCard(color: cardColor)
        .accessibilityElement(children: .contain)
    }

    private func macroRow(
        name: String,
        value: Double,
        caloriesPerGram: Double
    ) -> some View {
        let share = LogFoodPresentation.calorieShare(
            grams: value,
            caloriesPerGram: caloriesPerGram,
            totalCalories: calories
        )
        return VStack(spacing: OFJSpace.s6) {
            HStack(spacing: OFJSpace.s8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(accentColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(formattedMacro(value)) g")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .ofjNumericTextTransition(value: value)
            }
            ProgressView(value: share)
                .tint(accentColor)
                .accessibilityLabel(name)
                .accessibilityValue(
                    "\(formattedMacro(value)) grams, \(Int((share * 100).rounded())) percent of calories"
                )
        }
    }

    private var daySummary: String {
        guard dailyGoal > 0 else {
            return "\(Int((currentDayCalories + calories).rounded())) kcal"
        }
        let after = currentDayCalories + calories
        return "\(Int(after.rounded())) / \(Int(dailyGoal.rounded())) kcal"
    }

    private var dayProgress: some View {
        let segments = LogFoodCalorieSegments(logged: currentDayCalories, added: calories, goal: dailyGoal)
        return GeometryReader { proxy in
            HStack(spacing: 0) {
                accentColor.frame(width: proxy.size.width * segments.logged)
                accentColor.opacity(0.38).frame(width: proxy.size.width * (showAdded ? segments.added : 0))
                Color(red: 216/255, green: 102/255, blue: 105/255).opacity(0.45)
                    .frame(width: proxy.size.width * (showAdded ? segments.over : segments.loggedOver))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.14))
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.55), value: segments)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55).delay(0.2)) { showAdded = true }
        }
        .accessibilityElement()
        .accessibilityLabel("Daily calorie total after logging")
        .accessibilityValue(daySummary)
    }

    private func formattedMacro(_ value: Double) -> String {
        value.formatted(
            .number.precision(
                .fractionLength(value.rounded() == value ? 0 : 1)
            )
        )
    }
}

struct LogFoodCalorieSegments: Equatable {
    let logged: Double
    let added: Double
    let over: Double
    let loggedOver: Double

    init(logged earlier: Double, added food: Double, goal target: Double) {
        let earlier = max(0, earlier), after = earlier + max(0, food), goal = max(0, target)
        let scale = max(goal, after)
        let covered = goal > 0 ? min(earlier, goal) : earlier
        logged = scale > 0 ? covered / scale : 0
        added = scale > 0 ? ((goal > 0 ? min(after, goal) : after) - covered) / scale : 0
        over = goal > 0 ? max(0, after - goal) / scale : 0
        loggedOver = goal > 0 ? max(0, earlier - goal) / scale : 0
    }
}

private struct LogFoodHeaderIcon: View {
    let food: SavedFood
    let size: CGFloat
    let expanded: Bool
    let useGenerated: Bool
    let fullIcon: UIImage?

    var body: some View {
        let thumbnail = food.generatedIconImageData.flatMap { UIImage(data: $0) }
        let showsImage = (useGenerated || food.normalizedEmoji == nil) && thumbnail != nil
        let dimensions = (fullIcon ?? thumbnail)?.size
        let height: CGFloat = if expanded, showsImage, let dimensions, dimensions.width > 0 {
            size * dimensions.height / dimensions.width
        } else { size }
        ZStack {
            if showsImage, let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFit().opacity(fullIcon == nil ? 1 : 0)
                if let fullIcon { Image(uiImage: fullIcon).resizable().scaledToFit().transition(.opacity) }
            } else if let emoji = food.normalizedEmoji {
                Text(emoji).font(.system(size: size * 0.75))
            } else {
                Image(systemName: "fork.knife").font(.system(size: size * 0.55)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: height)
        .accessibilityHidden(true)
    }
}

// MARK: - Add Serving Mapping Sheet

/// A compact form for defining or editing a unit conversion for a food.
/// For example: "1 cup → 244 g" means the user can later enter "1 cup"
/// in the quantity picker and the app will scale macros accordingly.
/// The caller receives the completed `ServingMapping` via the `onSave` closure.
/// Internal (not private) so EditEntryView can reuse the same sheet.
struct AddServingMappingSheet: View {
    @Environment(\.dismiss) private var dismiss

    // Callback — parent handles the actual model mutation
    let onSave: (ServingMapping) -> Void

    /// Optional existing mapping to edit. When nil, the sheet is in "add" mode.
    let existing: ServingMapping?

    // ── From side ─────────────────────────────────────────────────
    @State private var fromValue: String
    @State private var fromUnit: String

    // ── To side ───────────────────────────────────────────────────
    @State private var toValue: String
    @State private var toUnit: String

    /// Convenience init for adding a new mapping (backward-compatible call site)
    init(onAdd: @escaping (ServingMapping) -> Void) {
        self.onSave = onAdd
        self.existing = nil
        _fromValue = State(initialValue: "1")
        _fromUnit = State(initialValue: "serving")
        _toValue = State(initialValue: "")
        _toUnit = State(initialValue: "g")
    }

    /// Init for editing an existing mapping — pre-fills fields
    init(existing: ServingMapping, onSave: @escaping (ServingMapping) -> Void) {
        self.onSave = onSave
        self.existing = existing
        let fv = existing.from.value
        _fromValue = State(initialValue: fv.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", fv) : String(format: "%.2f", fv))
        _fromUnit = State(initialValue: existing.from.unit)
        let tv = existing.to.value
        _toValue = State(initialValue: tv.truncatingRemainder(dividingBy: 1) == 0
            ? String(format: "%.0f", tv) : String(format: "%.2f", tv))
        _toUnit = State(initialValue: existing.to.unit)
    }

    private var isEditing: Bool { existing != nil }

    /// True when both sides have a valid positive number (enables Save button)
    private var isValid: Bool {
        guard let from = OFJNumericInput.parse(fromValue), let to = OFJNumericInput.parse(toValue),
              from > 0, to > 0,
              !fromUnit.trimmingCharacters(in: .whitespaces).isEmpty,
              !toUnit.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                // "From" side — user's input unit (e.g. 1 cup)
                Section {
                    HStack {
                        OFJNumericTextField(placeholder: "Amount", text: $fromValue)
                            .frame(width: 80)
                        Divider()
                        TextField("Unit (e.g. cup, slice)", text: $fromUnit)
                    }
                } header: {
                    Text("From")
                } footer: {
                    Text("The unit you measure or describe the food in.")
                }

                // "To" side — equivalent in a standard unit (e.g. 244 g)
                Section {
                    HStack {
                        OFJNumericTextField(placeholder: "Amount", text: $toValue)
                            .frame(width: 80)
                        Divider()
                        TextField("Unit (e.g. g, mL)", text: $toUnit)
                    }
                } header: {
                    Text("To")
                } footer: {
                    Text("The equivalent amount in a standard unit like grams or mL.")
                }

                // Preview — shows what the mapping will look like once saved
                if isValid {
                    Section("Preview") {
                        HStack(spacing: 6) {
                            Text("\(fromValue) \(fromUnit)")
                                .fontWeight(.medium)
                            Image(systemName: "arrow.right")
                                .foregroundStyle(.secondary)
                            Text("\(toValue) \(toUnit)")
                        }
                        .font(.subheadline)
                    }
                }
            }
            .navigationTitle(isEditing ? "Edit Unit Mapping" : "Add Unit Mapping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let mapping = ServingMapping(
                            from: ServingAmount(value: OFJNumericInput.parse(fromValue) ?? 1, unit: fromUnit.trimmingCharacters(in: .whitespaces)),
                            to: ServingAmount(value: OFJNumericInput.parse(toValue) ?? 0, unit: toUnit.trimmingCharacters(in: .whitespaces))
                        )
                        onSave(mapping)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
        }
    }
}

// MARK: - Editable Micro Row

private struct EditableMicroRow: View {
    let name: String
    let value: Double
    let unit: String
    let dailyValue: Double?
    let accentColor: Color
    let onValueChanged: (Double) -> Void

    @State private var text: String = ""
    @State private var isFocused = false

    private var progress: Double {
        guard let dv = dailyValue, dv > 0 else { return 0 }
        return min(value / dv, 1.0)
    }

    private var percentText: String {
        guard let dv = dailyValue, dv > 0 else { return "—" }
        return "\((value / dv * 100).formatted(.number.precision(.fractionLength(0))))%"
    }

    var body: some View {
        VStack(spacing: OFJSpace.s8) {
            HStack(spacing: OFJSpace.s8) {
                Text(name)
                    .font(.subheadline)
                Spacer()

                HStack(spacing: 2) {
                    OFJNumericTextField(
                        placeholder: "0",
                        text: $text,
                        isFocused: $isFocused,
                        font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .medium),
                        textAlignment: .right
                    )
                        .frame(minWidth: 48, idealWidth: 58, maxWidth: 68)
                        .onChange(of: text) { _, newVal in
                            if let d = OFJNumericInput.parse(newVal), d >= 0 {
                                onValueChanged(d)
                            }
                        }
                        .onChange(of: isFocused) { _, focused in
                            if !focused {
                                text = formattedValue
                            }
                        }
                        .accessibilityLabel(name)
                        .accessibilityValue("\(formattedValue) \(unit)")
                        .accessibilityHint("Double tap to edit this amount")
                    Text(unit)
                        .font(.subheadline)
                }

            }
            if dailyValue != nil {
                ProgressView(value: max(0, progress))
                    .tint(accentColor)
                    .accessibilityLabel(name)
                    .accessibilityValue("\(percentText) of daily goal")
            }
        }
        .padding(.vertical, OFJSpace.s12)
        .onAppear {
            text = formattedValue
        }
        .onChange(of: value) {
            guard !isFocused else { return }
            text = formattedValue
        }
    }

    private var formattedValue: String {
        value.formatted(
            .number.precision(
                .fractionLength(value.rounded() == value ? 0 : 1)
            )
        )
    }
}
