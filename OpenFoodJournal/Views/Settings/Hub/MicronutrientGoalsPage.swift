// OpenFoodJournal — Personal daily nutrient goals
import SwiftUI

struct MicronutrientGoalsPage: View {
    @Environment(UserGoals.self) private var goals
    @State private var search = ""
    @State private var editing: KnownMicronutrient?

    var body: some View {
        List {
            ForEach(KnownMicronutrient.Category.allCases, id: \.self) { category in
                let nutrients = KnownMicronutrients.all.filter {
                    $0.category == category && (search.isEmpty || $0.name.localizedStandardContains(search))
                }
                if !nutrients.isEmpty {
                    Section(category.rawValue) {
                        ForEach(nutrients) { nutrient in
                            Button {
                                editing = nutrient
                            } label: {
                                LabeledContent(nutrient.name) {
                                    let target = goals.target(for: nutrient)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(target > 0 ? "\(target.formatted()) \(nutrient.unit)" : "No target")
                                        if goals.micronutrientOverrides[nutrient.id] != nil {
                                            Text("Custom").font(.caption)
                                        }
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle("Micronutrient goals")
        .searchable(text: $search, prompt: "Find a nutrient")
        .sheet(item: $editing) { nutrient in
            MicronutrientTargetEditor(nutrient: nutrient, override: goals.micronutrientOverrides[nutrient.id]) {
                goals.setTarget($0, for: nutrient)
            }
        }
    }
}

private struct MicronutrientTargetEditor: View {
    let nutrient: KnownMicronutrient
    let override: Double?
    let save: (Double?) -> Void
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var input: String

    init(nutrient: KnownMicronutrient, override: Double?, save: @escaping (Double?) -> Void) {
        self.nutrient = nutrient
        self.override = override
        self.save = save
        let value = override ?? nutrient.dailyValue
        _input = State(initialValue: value > 0 ? value.formatted(.number.grouping(.never)) : "")
    }

    private var parsed: Double? {
        let amount = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = amount.components(separatedBy: locale.decimalSeparator ?? ".")
        guard parts.count <= 2, parts.joined().allSatisfy(\.isNumber) else { return nil }
        let value = try? FloatingPointFormatStyle<Double>.number.locale(locale).parseStrategy.parse(amount)
        guard let value, value.isFinite, value > 0 else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Daily goal") {
                        TextField("Amount", text: $input)
                            .ofjEditableField()
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Daily goal in \(nutrient.unit)")
                        Text(nutrient.unit).foregroundStyle(.secondary)
                    }
                } footer: {
                    if nutrient.dailyValue > 0 {
                        Text("FDA Daily Value: \(nutrient.dailyValue.formatted()) \(nutrient.unit).")
                    } else {
                        Text("This nutrient has no FDA Daily Value.")
                    }
                }
                if override != nil {
                    Button(nutrient.dailyValue > 0 ? "Use FDA Daily Value" : "Remove personal goal") {
                        save(nil)
                        dismiss()
                    }
                }
            }
            .navigationTitle(nutrient.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let parsed { save(parsed); dismiss() }
                    }
                    .disabled(parsed == nil)
                }
            }
        }
    }
}
