// OpenFoodJournal — NewContainerSheet
// Lets the user either start tracking a changing gross container weight or
// immediately log a food portion measured with an empty-container tare.
// Step 1: Pick a food from the Food Bank (or enter manually)
// Step 2: Enter grams per serving and choose the weight workflow
// AGPL-3.0 License

import SwiftUI
import UIKit
import SwiftData

private enum ContainerStartWeightMethod: String, CaseIterable, Identifiable {
    case total
    case tare

    var id: Self { self }

    var title: String {
        switch self {
        case .total: "Enter Weight"
        case .tare: "Use Tare"
        }
    }
}

private enum NewContainerField: Hashable {
    case gramsPerServing
    case totalWeight
    case tareWeight
    case loadedWeight
}

/// A direct entry point (completed container or scan) opens the weight sheet
/// immediately. Starting from Containers opens the picker, which owns its own
/// search state and presents the weight sheet above it.
struct NewContainerSheet: View {
    let preselectedFood: SavedFood?
    let logDate: Date

    init(preselectedFood: SavedFood? = nil, logDate: Date = .now) {
        self.preselectedFood = preselectedFood
        self.logDate = logDate
    }

    var body: some View {
        if let preselectedFood {
            ContainerStartTrackingSheet(food: preselectedFood, logDate: logDate)
        } else {
            ContainerFoodPickerSheet(logDate: logDate)
        }
    }
}

private struct ContainerFoodPickerSheet: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SavedFood.name) private var savedFoods: [SavedFood]
    @Query(sort: \TrackedContainer.startDate, order: .reverse) private var allContainers: [TrackedContainer]
    @State private var selectedFood: SavedFood?
    @State private var searchText = ""
    @State private var completedTracking = false
    let logDate: Date

    private var filteredFoods: [SavedFood] {
        ContainerFoodPickerOrdering.allFoods(savedFoods, searchText: searchText)
    }

    private var recentlyUsedFoods: [SavedFood] {
        ContainerFoodPickerOrdering.recentFoods(savedFoods, containers: allContainers, limit: 8)
    }

    var body: some View {
        NavigationStack {
            foodPicker
                .navigationTitle("Pick a Food")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
                .sheet(item: $selectedFood, onDismiss: {
                    if completedTracking {
                        completedTracking = false
                        dismiss()
                    }
                }) { food in
                    ContainerStartTrackingSheet(food: food, logDate: logDate) {
                        // On successful tracking/logging, close the picker only
                        // after its child sheet has dismissed. Closing the child
                        // with X or a swipe leaves the picker/search intact.
                        completedTracking = true
                    }
                }
        }
    }

    // MARK: - Food Picker

    /// Searchable list of saved foods to pick for container tracking
    private var foodPicker: some View {
        Group {
            if savedFoods.isEmpty {
                // No saved foods — can't track a container without a food reference
                ContentUnavailableView {
                    Label(foodCollectionName.emptyTitle, systemImage: "refrigerator")
                } description: {
                    Text("Save a food from a scan or manual entry first, then you can track its container.")
                }
            } else {
                List {
                    // Recently used foods from past containers
                    if searchText.isEmpty, !recentlyUsedFoods.isEmpty {
                        Section("Recently Used") {
                            ForEach(recentlyUsedFoods) { food in
                                Button {
                                    selectedFood = food
                                } label: {
                                    SavedFoodRowView(food: food)
                                }
                                .accessibilityIdentifier("container.picker.recent.\(food.id.uuidString)")
                                .tint(.primary)
                            }
                        }
                    }

                    // All foods section
                    Section(recentlyUsedFoods.isEmpty || !searchText.isEmpty ? "" : "All Foods") {
                        ForEach(filteredFoods) { food in
                            Button {
                                selectedFood = food
                            } label: {
                                SavedFoodRowView(food: food)
                            }
                            .accessibilityIdentifier("container.picker.all.\(food.id.uuidString)")
                            .tint(.primary)
                        }
                    }
                }
                .listStyle(.plain)
                .searchable(text: $searchText, prompt: "Search foods")
            }
        }
    }

}

private struct ContainerStartTrackingSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Query(sort: \TrackedContainer.startDate, order: .reverse) private var allContainers: [TrackedContainer]

    let food: SavedFood
    let logDate: Date
    var onCompleted: () -> Void

    @State private var gramsPerServingText: String
    @State private var weightMethod: ContainerStartWeightMethod = .total
    @State private var startWeightText = ""
    @State private var tareWeightText = ""
    @State private var loadedWeightText = ""
    @State private var selectedMealType: MealType = .snack
    @State private var mealTypeWasEdited = false
    @State private var didApplyDefaultMealType = false
    @State private var focusedField: NewContainerField?

    init(food: SavedFood, logDate: Date, onCompleted: @escaping () -> Void = {}) {
        self.food = food
        self.logDate = logDate
        self.onCompleted = onCompleted
        _gramsPerServingText = State(initialValue: ContainerServingWeight.grams(for: food).map(Self.formatInitialWeight) ?? "")
    }

    /// The latest completed end weight for the selected food, used as the next
    /// container's editable starting weight.
    private var selectedFoodLastEndWeight: Double? {
        TrackedContainer.mostRecentEndWeight(for: food.id, in: allContainers)
    }

    var body: some View {
        NavigationStack {
            weightForm
                .navigationTitle(navigationTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("Close")
                        .accessibilityIdentifier("container.tracking.close")
                    }
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { focusedField = nil }
                    }
                }
                .onChange(of: food.id, initial: true) {
                    prefillStartWeightFromHistory()
                }
                .onAppear {
                    applyDefaultMealTypeIfNeeded()
                }
        }
    }

    // MARK: - Weight Form

    /// Form for entering grams per serving and starting container weight
    private var weightForm: some View {
        ScrollView {
            VStack(spacing: 24) {
                // Selected food summary
                selectedFoodHeader

                // Grams per serving input
                VStack(alignment: .leading, spacing: 8) {
                    Text("Grams per serving")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text("How many grams is one serving? Check the nutrition label.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack {
                        OFJNumericTextField(
                            placeholder: "e.g. 39",
                            text: $gramsPerServingText,
                            isFocused: $focusedField.numericFocus(equals: .gramsPerServing),
                            font: .ofjRoundedSystemFont(ofSize: 24, weight: .bold)
                        )
                        Text("g")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color(uiColor: .quaternarySystemFill), in: .rect(cornerRadius: 12))
                }

                // Starting weight method
                VStack(alignment: .leading, spacing: 8) {
                    Text("Weight method")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text("Track a gross starting weight over time, or use an empty-container tare to log the food on the scale now.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Picker("Starting weight method", selection: $weightMethod) {
                        ForEach(ContainerStartWeightMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityHint("Choose whether to start tracking a gross weight or log a tared food portion now")

                    switch weightMethod {
                    case .total:
                        totalWeightInput
                    case .tare:
                        tareWeightInputs
                    }
                }
                .animation(.spring(duration: 0.2), value: weightMethod)

                // The selected weight method owns the outcome: gross weight
                // starts tracking, while a complete tare measurement logs now.
                Button {
                    performPrimaryAction()
                } label: {
                    Label(primaryActionTitle, systemImage: primaryActionIcon)
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isFormValid)
                .accessibilityIdentifier("container.tracking.submit")
            }
            .padding()
        }
    }

    // MARK: - Starting Weight

    private var totalWeightInput: some View {
        VStack(alignment: .leading, spacing: 8) {
            weightField(
                title: "Container + food",
                explanation: "Place the container on a scale. Include the container itself.",
                placeholder: "e.g. 500",
                text: $startWeightText,
                field: .totalWeight
            )

            if let selectedFoodLastEndWeight {
                Text("Last end weight: \(formatWeight(selectedFoodLastEndWeight))g")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .ofjNumericTextTransition(value: selectedFoodLastEndWeight)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .leading)))
    }

    private var tareWeightInputs: some View {
        VStack(alignment: .leading, spacing: 12) {
            weightField(
                title: "Empty container",
                explanation: "Weigh the empty bowl, including any lid or accessories you will keep on it.",
                placeholder: "e.g. 350",
                text: $tareWeightText,
                field: .tareWeight
            )

            weightField(
                title: "Container + food",
                explanation: "Add the food, then weigh the same container again.",
                placeholder: "e.g. 500",
                text: $loadedWeightText,
                field: .loadedWeight
            )

            if let foodWeight = tareCalculation?.initialFoodWeight {
                HStack {
                    Label("Food to log", systemImage: "plus.circle.fill")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Spacer()
                    Text("\(formatWeight(foodWeight))g")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .ofjNumericTextTransition(value: foodWeight)
                }
                .padding()
                .glassEffect(in: .rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Food to log \(formatWeight(foodWeight)) grams")
            } else if let tareValidationMessage {
                Label(tareValidationMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel(tareValidationMessage)
            }

            Text("This logs the measured food immediately. It does not create an active tracked container.")
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                Text("Log as")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Meal", selection: mealTypeBinding) {
                    ForEach(MealType.allCases) { meal in
                        Text(meal.rawValue.capitalized).tag(meal)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .transition(.opacity.combined(with: .move(edge: .trailing)))
    }

    private func weightField(
        title: String,
        explanation: String,
        placeholder: String,
        text: Binding<String>,
        field: NewContainerField
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline)
                .fontWeight(.medium)
            Text(explanation)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                OFJNumericTextField(
                    placeholder: placeholder,
                    text: text,
                    isFocused: $focusedField.numericFocus(equals: field),
                    font: .ofjRoundedSystemFont(ofSize: 24, weight: .bold)
                )
                    .accessibilityLabel(title)
                Text("g")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding()
            .background(Color(uiColor: .quaternarySystemFill), in: .rect(cornerRadius: 12))
        }
    }

    // MARK: - Selected Food Header

    private var selectedFoodHeader: some View {
        let summary = FoodRowPresentation(trackingFood: food)
        return FoodSummaryRowView(summary: summary, iconFood: food) {
            if let grams = OFJNumericInput.parse(gramsPerServingText), grams > 0 {
                Text("\(formatWeight(grams)) g")
                    .font(.body.weight(.medium))
                    .monospacedDigit()
                    .accessibilityLabel("Serving weight \(formatWeight(grams)) grams")
                    .accessibilityIdentifier("container.tracking.serving-weight")
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Serving weight unknown")
                    .accessibilityIdentifier("container.tracking.serving-weight")
            }
        }
    }

    // MARK: - Validation

    private var isFormValid: Bool {
        selectedWeightAction != nil
    }

    private var tareCalculation: ContainerWeightCalculation? {
        guard let tareWeight = OFJNumericInput.parse(tareWeightText),
              let loadedWeight = OFJNumericInput.parse(loadedWeightText) else {
            return nil
        }
        return ContainerWeightCalculation(
            tareWeight: tareWeight,
            initialGrossWeight: loadedWeight,
            endingGrossWeight: nil
        )
    }

    private var selectedWeightAction: ContainerWeightAction? {
        guard let gramsPerServing = OFJNumericInput.parse(gramsPerServingText) else { return nil }
        switch weightMethod {
        case .total:
            guard let initialGrossWeight = OFJNumericInput.parse(startWeightText) else { return nil }
            return ContainerWeightAction.enterWeight(
                initialGrossWeight: initialGrossWeight,
                gramsPerServing: gramsPerServing
            )
        case .tare:
            guard let emptyContainerWeight = OFJNumericInput.parse(tareWeightText),
                  let loadedGrossWeight = OFJNumericInput.parse(loadedWeightText) else {
                return nil
            }
            return ContainerWeightAction.useTare(
                emptyContainerWeight: emptyContainerWeight,
                loadedGrossWeight: loadedGrossWeight,
                gramsPerServing: gramsPerServing
            )
        }
    }

    private var tareValidationMessage: String? {
        guard !tareWeightText.isEmpty || !loadedWeightText.isEmpty else { return nil }
        guard let tareWeight = OFJNumericInput.parse(tareWeightText),
              tareWeight.isFinite,
              tareWeight > 0 else {
            return "Enter a positive empty-container weight."
        }
        guard let loadedWeight = OFJNumericInput.parse(loadedWeightText),
              loadedWeight.isFinite,
              loadedWeight > 0 else {
            return "Enter the container-and-food weight."
        }
        guard loadedWeight > tareWeight else {
            return "Container + food must be heavier than the empty container."
        }
        return nil
    }

    // MARK: - Helpers

    private var navigationTitle: String {
        weightMethod == .tare ? "Log by Tare" : "Start Tracking"
    }

    private var primaryActionTitle: String {
        weightMethod == .tare ? "Log to Journal" : "Start Tracking"
    }

    private var primaryActionIcon: String {
        weightMethod == .tare ? "book.pages.fill" : "scalemass"
    }

    private var mealTypeBinding: Binding<MealType> {
        Binding {
            selectedMealType
        } set: { newValue in
            selectedMealType = newValue
            mealTypeWasEdited = true
        }
    }

    private var mealTypeForLog: MealType {
        mealTypeWasEdited ? selectedMealType : mealTimeSettings.mealType()
    }

    private func performPrimaryAction() {
        guard let action = selectedWeightAction else {
            return
        }

        switch action {
        case let .startTracking(initialGrossWeight, gramsPerServing):
            persistGramMappingIfNeeded(for: food, gramsPerServing: gramsPerServing)
            let container = TrackedContainer.from(
                food,
                startWeight: initialGrossWeight,
                gramsPerServing: gramsPerServing
            )
            modelContext.insert(container)
            try? modelContext.save()
            tursoMirror.scheduleMirror(reason: "container_created")

        case let .logTaredFood(plan):
            persistGramMappingIfNeeded(for: food, gramsPerServing: plan.gramsPerServing)
            nutritionStore.logTaredFood(
                plan,
                from: food,
                mealType: mealTypeForLog,
                to: logDate
            )
        }

        onCompleted()
        dismiss()
    }

    private func persistGramMappingIfNeeded(
        for food: SavedFood,
        gramsPerServing: Double
    ) {
        let hasGramMapping = food.servingMappings.contains {
            $0.to.unit.lowercased() == "g"
        }
        guard !hasGramMapping else { return }

        let unit = food.servingUnit ?? "serving"
        let quantity = food.servingQuantity ?? 1
        food.servingMappings.append(
            ServingMapping(
                from: ServingAmount(value: quantity, unit: unit),
                to: ServingAmount(value: gramsPerServing, unit: "g")
            )
        )
    }

    private func applyDefaultMealTypeIfNeeded() {
        guard !didApplyDefaultMealType else { return }
        selectedMealType = mealTimeSettings.mealType()
        didApplyDefaultMealType = true
    }

    private func prefillStartWeightFromHistory() {
        startWeightText = selectedFoodLastEndWeight.map(formatWeight) ?? ""
    }

    private func formatWeight(_ weight: Double) -> String {
        Self.formatInitialWeight(weight)
    }

    private static func formatInitialWeight(_ weight: Double) -> String {
        var text = String(format: "%.3f", weight)
        while text.last == "0" {
            text.removeLast()
        }
        if text.last == "." {
            text.removeLast()
        }
        return text
    }
}


/// A known weight for the stored full serving basis, not an estimate. The
/// form remains blank/editable when the food has no valid mass conversion.
enum ContainerServingWeight {
    static func grams(for food: SavedFood) -> Double? {
        let quantity = food.servingQuantity ?? 1
        guard quantity.isFinite, quantity > 0 else { return nil }
        let converter = ServingConverter(
            calories: food.calories, protein: food.protein, carbs: food.carbs, fat: food.fat,
            quantity: quantity, unit: food.servingUnit ?? "serving", serving: food.serving,
            mappings: food.servingMappings
        )
        guard let factor = converter.conversionFactor(for: "g") else { return nil }
        let grams = quantity * factor
        return grams.isFinite && grams > 0 ? grams : nil
    }
}
