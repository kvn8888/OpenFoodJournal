// OpenFoodJournal — Log Food nutrition preview and in-place template editing.
// AGPL-3.0 License

import SwiftUI
import UIKit

struct LogFoodNutritionCard: View {
    @Environment(UserGoals.self) private var goals
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsMicronutrients = false
    @ScaledMetric(relativeTo: .largeTitle) private var calorieFontSize: CGFloat = 42

    let calories: Double
    let fat: Double
    let carbs: Double
    let protein: Double
    let currentDayTotals: JournalDayTotals
    let accentColor: Color
    /// A draft is present exclusively in edit mode. Logging never mutates it.
    let editDraft: LogFoodEditDraft?
    let scaledMicronutrients: [String: MicronutrientValue]
    let onMicronutrientValueChanged: (String, Double) -> Void

    private var isEditing: Bool { editDraft != nil }

    private var calorieFont: Font { .system(size: calorieFontSize, weight: .bold, design: .rounded) }

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s16) {
            // Keep the calorie headline and each nutrient row in the same tree
            // when editing. Only their trailing values and bar heights change.
            VStack(alignment: .leading, spacing: isEditing ? 0 : OFJSpace.s16) {
                calorieHeadline
                LogFoodGoalBar(
                    segments: LogFoodGoalSegments(
                        logged: currentDayTotals.calories,
                        added: calories,
                        goal: goals.dailyCalories
                    ),
                    accentColor: accentColor,
                    stagger: 0,
                    accessibilityName: "Daily calorie total after logging",
                    accessibilitySummary: daySummary
                )
                .modifier(LogFoodCollapsingBar(isEditing: isEditing))
            }
            macroRow(name: "Protein", key: \.protein, value: protein,
                     logged: currentDayTotals.protein, goal: goals.dailyProtein,
                     caloriesPerGram: 4, stagger: 0.06)
            macroRow(name: "Carbs", key: \.carbs, value: carbs,
                     logged: currentDayTotals.carbs, goal: goals.dailyCarbs,
                     caloriesPerGram: 4, stagger: 0.12)
            macroRow(name: "Fat", key: \.fat, value: fat,
                     logged: currentDayTotals.fat, goal: goals.dailyFat,
                     caloriesPerGram: 9, stagger: 0.18)
            Divider()
            micronutrientSection
        }
        .padding(OFJSpace.s16)
        .modifier(NutritionSurface())
        .accessibilityElement(children: .contain)
    }

    private var calorieHeadline: some View {
        HStack(alignment: .firstTextBaseline, spacing: OFJSpace.s6) {
            if let editDraft {
                @Bindable var draft = editDraft
                OFJNumericTextField(
                    placeholder: "0",
                    text: $draft.calories,
                    font: .monospacedDigitSystemFont(ofSize: calorieFontSize, weight: .bold),
                    textAlignment: .left
                )
                    .frame(minWidth: 64, maxWidth: 144)
                    .modifier(LogFoodEditFieldBackground())
                    .accessibilityLabel("Calories per serving")
                    .accessibilityIdentifier("log-food.edit.calories")
                    .transition(.opacity)
            } else {
                Text(calories.formatted(.number.precision(.fractionLength(0))))
                    .font(calorieFont)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .ofjNumericTextTransition(value: calories)
                    .transition(.opacity)
            }
            Text("kcal")
                .font(.headline)
                .foregroundStyle(.secondary)
            Spacer(minLength: OFJSpace.s4)
            if let editDraft {
                Text(servingCaption(editDraft.servingSize))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
                    .transition(.opacity)
            } else {
                Text(daySummary)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .ofjNumericTextTransition(value: currentDayTotals.calories + calories)
                    .transition(.opacity)
            }
        }
    }

    private func servingCaption(_ label: String) -> String {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return label.isEmpty ? "per serving" : "per serving · \(label)"
    }

    private func macroRow(
        name: String,
        key: ReferenceWritableKeyPath<LogFoodEditDraft, String>,
        value: Double,
        logged: Double,
        goal: Double,
        caloriesPerGram: Double,
        stagger: Double
    ) -> some View {
        let rawShare = LogFoodPresentation.calorieShare(
            grams: value, caloriesPerGram: caloriesPerGram, totalCalories: calories
        )
        let share = rawShare.isFinite ? rawShare : 0
        return VStack(spacing: isEditing ? 0 : OFJSpace.s6) {
            HStack(spacing: OFJSpace.s8) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(accentColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: OFJSpace.s4)
                if let editDraft {
                    TextField("0", text: Binding(
                        get: { editDraft[keyPath: key] },
                        set: { editDraft[keyPath: key] = $0 }
                    ))
                    .keyboardType(.decimalPad)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
                    .frame(minWidth: 52, maxWidth: 96)
                    .modifier(LogFoodEditFieldBackground())
                    .accessibilityLabel("\(name) grams per serving")
                    .accessibilityIdentifier("log-food.edit.\(name.lowercased())")
                    .transition(.opacity)
                    Text("g")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .transition(.opacity)
                } else {
                    Text("\(formattedMacro(value)) g")
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .ofjNumericTextTransition(value: value)
                        .transition(.opacity)
                }
            }
            if goal.isFinite && goal > 0 {
                LogFoodGoalBar(
                    segments: LogFoodGoalSegments(logged: logged, added: value, goal: goal),
                    accentColor: accentColor,
                    stagger: stagger,
                    accessibilityName: name,
                    accessibilitySummary: "\(formattedMacro(value)) grams; \(formattedMacro(logged + value)) of \(formattedMacro(goal)) grams today after logging"
                )
                .modifier(LogFoodCollapsingBar(isEditing: isEditing))
            } else {
                // A missing goal is not a zero-gram prescription; retain the
                // old share-of-food-calories meaning in this case.
                ProgressView(value: share)
                    .tint(accentColor)
                    .accessibilityLabel(name)
                    .accessibilityValue(
                        "\(formattedMacro(value)) grams; \(Int((share * 100).rounded())) percent of calories"
                    )
                    .modifier(LogFoodCollapsingBar(isEditing: isEditing))
            }
        }
    }

    private var daySummary: String {
        let after = (currentDayTotals.calories + calories).formatted(.number.precision(.fractionLength(0)))
        guard goals.dailyCalories.isFinite, goals.dailyCalories > 0 else { return "\(after) kcal" }
        let target = goals.dailyCalories.formatted(.number.precision(.fractionLength(0)))
        return "\(after) / \(target) kcal"
    }

    private var micronutrientSection: some View {
        let recorded = LogFoodPresentation.orderedMicronutrientKeys(
            editDraft.map { Array($0.micronutrientValues.keys) } ?? Array(scaledMicronutrients.keys)
        )
        let ids = Set(recorded.map { KnownMicronutrients.find($0)?.id ?? $0 })
        let missing = KnownMicronutrients.all.filter { !ids.contains($0.id) }
        return DisclosureGroup(isExpanded: Binding(
            get: { isEditing || showsMicronutrients },
            set: { if !isEditing { showsMicronutrients = $0 } }
        )) {
            ForEach(recorded, id: \.self) { key in
                let nutrient = KnownMicronutrients.find(key)
                let scaled = scaledMicronutrients[key]
                LogFoodMicronutrientRow(
                    key: key,
                    name: nutrient?.name ?? key,
                    scaled: scaled,
                    dailyValue: scaled.flatMap { base in
                        nutrient.flatMap {
                            NutritionAnalytics.convert(goals.target(for: $0), from: NutritionAnalytics.normalizedUnit($0.unit),
                                                       to: NutritionAnalytics.normalizedUnit(base.unit))
                        }
                    },
                    accentColor: accentColor,
                    editDraft: editDraft,
                    onValueChanged: { onMicronutrientValueChanged(key, $0) }
                )
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            }
            if let editDraft {
                Menu {
                    ForEach(editDraft.availableMicronutrients) { nutrient in
                        Button(nutrient.name) {
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : .smooth(duration: 0.35)) {
                                editDraft.addMicronutrient(nutrient)
                            }
                        }
                    }
                } label: {
                    Label("Add Micronutrient", systemImage: "plus.circle")
                        .foregroundStyle(accentColor)
                        .frame(minHeight: 44)
                }
                .disabled(editDraft.availableMicronutrients.isEmpty)
                .accessibilityIdentifier("log-food.edit.add-micronutrient")
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
            } else if !missing.isEmpty {
                DisclosureGroup("\(missing.count) not recorded") {
                    ForEach(missing) { nutrient in
                        HStack { Text(nutrient.name); Spacer(); Text("—") }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(nutrient.name), not recorded")
                    }
                }
                .foregroundStyle(.secondary)
                .transition(.opacity)
            }
        } label: {
            HStack {
                Text("Micronutrients")
                Spacer()
                Text("\(recorded.count) recorded")
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .accessibilityIdentifier("log-food.micronutrients")
        }
        .font(.subheadline)
        .tint(.secondary)
        .clipped()
        .transaction(value: isEditing) { transaction in
            // The editor automatically opens this disclosure. Finish its forced
            // close before the serving controls move into the vacated space.
            if !showsMicronutrients {
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        }
    }

    private func formattedMacro(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value.rounded() == value ? 0 : 1)))
    }
}

private struct LogFoodEditFieldBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, OFJSpace.s6)
            .padding(.vertical, OFJSpace.s4)
            .background(.quaternary, in: .rect(cornerRadius: OFJRadius.badge))
    }
}

/// Width and color are driven by the same goal scale for all four nutrients.
/// Reveals begin at the prior segment and stagger in the specified row order.
private struct LogFoodGoalBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var didReveal = false
    let segments: LogFoodGoalSegments
    let accentColor: Color
    let stagger: Double
    let accessibilityName: String
    let accessibilitySummary: String

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                accentColor.frame(width: proxy.size.width * segments.logged)
                accentColor.opacity(0.38)
                    .frame(width: proxy.size.width * (didReveal || reduceMotion ? segments.added : 0))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.55).delay(0.2 + stagger), value: didReveal)
                OFJColor.calendarOverGoalRGB.color.opacity(0.45)
                    .frame(width: proxy.size.width * (didReveal || reduceMotion ? segments.over : segments.loggedOver))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.55).delay(0.75 + stagger), value: didReveal)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.14))
            .clipShape(Capsule())
        }
        .frame(height: 4)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.55), value: segments)
        .onAppear { didReveal = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityName)
        .accessibilityValue(accessibilitySummary)
    }
}

/// Keep bars mounted in the nutrition card, changing height and opacity rather
/// than replacing any of the surrounding nutrient rows.
private struct LogFoodCollapsingBar: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isEditing: Bool

    func body(content: Content) -> some View {
        content
            .frame(height: isEditing ? 0 : 4)
            .clipped()
            .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: isEditing)
            .opacity(isEditing ? 0 : 1)
            .accessibilityHidden(isEditing)
    }
}

struct LogFoodGoalSegments: Equatable {
    let logged: Double
    let added: Double
    let over: Double
    let loggedOver: Double

    init(logged earlier: Double, added food: Double, goal target: Double) {
        let earlier = earlier.isFinite ? max(0, earlier) : 0
        let food = food.isFinite ? max(0, food) : 0
        let goal = target.isFinite ? max(0, target) : 0
        let after = earlier + food
        let scale = max(goal, after)
        guard scale.isFinite, scale > 0 else {
            logged = 0
            added = 0
            over = 0
            loggedOver = 0
            return
        }
        let covered = goal > 0 ? min(earlier, goal) : earlier
        logged = covered / scale
        added = ((goal > 0 ? min(after, goal) : after) - covered) / scale
        over = goal > 0 ? max(0, after - goal) / scale : 0
        loggedOver = goal > 0 ? max(0, earlier - goal) / scale : 0
    }
}

/// A single micronutrient row survives the edit/log transition. In log mode the
/// existing amount editor adjusts the current portion; in edit mode the same
/// row edits the per-serving draft and can change its unit or be removed.
private struct LogFoodMicronutrientRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text: String = ""
    @State private var isFocused = false

    let key: String
    let name: String
    let scaled: MicronutrientValue?
    let dailyValue: Double?
    let accentColor: Color
    let editDraft: LogFoodEditDraft?
    let onValueChanged: (Double) -> Void

    private var isEditing: Bool { editDraft != nil }
    private var progress: Double {
        guard let dailyValue, dailyValue > 0, let scaled else { return 0 }
        return min(max(0, scaled.value / dailyValue), 1)
    }
    private var percentText: String {
        guard let dailyValue, dailyValue > 0, let scaled else { return "—" }
        return "\((scaled.value / dailyValue * 100).formatted(.number.precision(.fractionLength(0))))%"
    }
    private var formattedValue: String {
        let value = scaled?.value ?? 0
        return value.formatted(.number.precision(.fractionLength(value.rounded() == value ? 0 : 1)))
    }

    private var amountBinding: Binding<String> {
        guard let editDraft else {
            return Binding(get: { text }, set: { newValue in
                text = newValue
                if let value = OFJNumericInput.parse(newValue), value >= 0 {
                    onValueChanged(value)
                }
            })
        }
        return Binding(
            get: { editDraft.micronutrientValues[key] ?? "" },
            set: { value in
                guard editDraft.micronutrientValues[key] != nil else { return }
                editDraft.micronutrientValues[key] = value
            }
        )
    }

    var body: some View {
        VStack(spacing: isEditing ? 0 : OFJSpace.s8) {
            HStack(spacing: OFJSpace.s8) {
                if let editDraft {
                    Button(role: .destructive) {
                        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : .smooth(duration: 0.35)) {
                            editDraft.removeMicronutrient(key)
                        }
                    } label: {
                        Image(systemName: "minus.circle")
                            .foregroundStyle(.red)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(name)")
                    .accessibilityIdentifier("log-food.edit.micro.\(key).remove")
                    .transition(.opacity)
                }
                Text(name)
                    .font(.subheadline)
                Spacer(minLength: OFJSpace.s4)
                HStack(spacing: OFJSpace.s2) {
                    // Keep the existing caret-stable numeric field for
                    // per-log and per-template edits alike.
                    OFJNumericTextField(
                        placeholder: "0",
                        text: amountBinding,
                        isFocused: $isFocused,
                        font: .monospacedDigitSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .medium),
                        textAlignment: .right
                    )
                    .frame(minWidth: 48, idealWidth: 58, maxWidth: 68)
                    .padding(.horizontal, isEditing ? OFJSpace.s4 : 0)
                    .padding(.vertical, isEditing ? OFJSpace.s4 : 0)
                    .background {
                        RoundedRectangle(cornerRadius: OFJRadius.badge)
                            .fill(.quaternary)
                            .opacity(isEditing ? 1 : 0)
                    }
                    .accessibilityLabel(isEditing ? "\(name) amount per serving" : name)
                    .accessibilityValue(isEditing ? (editDraft?.micronutrientValues[key] ?? "") : "\(formattedValue) \(scaled?.unit ?? "")")
                    .accessibilityHint("Double tap to edit this amount")
                    .accessibilityIdentifier(isEditing ? "log-food.edit.micro.\(key).value" : "log-food.micro.\(key).value")

                    if let editDraft {
                        TextField("unit", text: Binding(
                            get: { editDraft.micronutrientUnits[key] ?? "" },
                            set: { unit in
                                guard editDraft.micronutrientValues[key] != nil else { return }
                                editDraft.micronutrientUnits[key] = unit
                            }
                        ))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.subheadline)
                        .multilineTextAlignment(.leading)
                        .frame(minWidth: 32, maxWidth: 50)
                        .modifier(LogFoodEditFieldBackground())
                        .accessibilityLabel("\(name) unit")
                        .accessibilityIdentifier("log-food.edit.micro.\(key).unit")
                        .transition(.opacity)
                    } else {
                        Text(scaled?.unit ?? "")
                            .font(.subheadline)
                            .transition(.opacity)
                    }
                }
            }
            if dailyValue != nil {
                ProgressView(value: progress)
                    .tint(accentColor)
                    .accessibilityLabel(name)
                    .accessibilityValue("\(percentText) of daily goal")
                    .modifier(LogFoodCollapsingBar(isEditing: isEditing))
            }
        }
        .padding(.vertical, isEditing ? OFJSpace.s4 : OFJSpace.s12)
        .onAppear { text = formattedValue }
        .onChange(of: scaled?.value) {
            guard !isFocused else { return }
            text = formattedValue
        }
        .onChange(of: isFocused) { _, focused in
            if !focused && !isEditing { text = formattedValue }
        }
        .onChange(of: isEditing) {
            isFocused = false
            text = formattedValue
        }
    }
}
