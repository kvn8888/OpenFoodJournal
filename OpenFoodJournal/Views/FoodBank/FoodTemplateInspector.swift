// OpenFoodJournal — Food Bank template inspector (iPad Design B)
// AGPL-3.0 License
//
// On iPad the Food Bank keeps its search field and sorted results visible
// while one saved food is open beside them. The pane separates the two
// things a person can do with a saved food: log a serving (opens the usual
// Log Food sheet) and edit the template, which changes only future logs.
// Template edits are a draft owned by the Food Bank above the layout, so a
// resize, rotation or Back from a compact pushed page keeps them.

import SwiftUI
import SwiftData

@Observable
@MainActor
final class FoodBankSelection {
    var selectedFoodID: UUID?
    var isDetailPushed = false
    private(set) var drafts: [UUID: FoodTemplateDraft] = [:]

    func select(_ food: SavedFood) {
        if drafts[food.id] == nil { drafts[food.id] = FoodTemplateDraft(food: food) }
        selectedFoodID = food.id
    }

    func clear() {
        selectedFoodID = nil
        isDetailPushed = false
    }

    func draft(for id: UUID) -> FoodTemplateDraft? { drafts[id] }
    func hasUnsavedChanges(_ id: UUID) -> Bool { drafts[id]?.isDirty == true }

    func save(_ food: SavedFood, context: ModelContext, mirror: TursoMirrorService) {
        guard let draft = drafts[food.id], draft.isValid else { return }
        draft.apply(to: food)
        try? context.save()
        mirror.scheduleMirror(reason: "saved_food_updated")
        drafts[food.id] = FoodTemplateDraft(food: food)
    }

    func revert(_ food: SavedFood) {
        drafts[food.id] = FoodTemplateDraft(food: food)
    }
}

/// Buffered template fields, applied together on Save like `EditFoodSheet`.
@Observable
@MainActor
final class FoodTemplateDraft {
    private let original: Snapshot
    var name: String
    var brand: String
    var servingSize: String
    var calories: String
    var protein: String
    var carbs: String
    var fat: String

    private struct Snapshot: Equatable {
        var name, brand, servingSize, calories, protein, carbs, fat: String
    }

    init(food: SavedFood) {
        let snapshot = Snapshot(
            name: food.name,
            brand: food.brand ?? "",
            servingSize: food.servingSize ?? "",
            calories: String(format: "%.0f", food.calories),
            protein: String(format: "%.1f", food.protein),
            carbs: String(format: "%.1f", food.carbs),
            fat: String(format: "%.1f", food.fat)
        )
        original = snapshot
        name = snapshot.name
        brand = snapshot.brand
        servingSize = snapshot.servingSize
        calories = snapshot.calories
        protein = snapshot.protein
        carbs = snapshot.carbs
        fat = snapshot.fat
    }

    private var current: Snapshot {
        Snapshot(name: name, brand: brand, servingSize: servingSize,
                 calories: calories, protein: protein, carbs: carbs, fat: fat)
    }

    var isDirty: Bool { current != original }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && [calories, protein, carbs, fat].allSatisfy { (OFJNumericInput.parse($0) ?? -1) >= 0 }
    }

    func apply(to food: SavedFood) {
        food.name = name.trimmingCharacters(in: .whitespaces)
        let trimmedBrand = brand.trimmingCharacters(in: .whitespaces)
        food.brand = trimmedBrand.isEmpty ? nil : trimmedBrand
        let trimmedServing = servingSize.trimmingCharacters(in: .whitespaces)
        food.servingSize = trimmedServing.isEmpty ? nil : trimmedServing
        food.calories = OFJNumericInput.parse(calories) ?? food.calories
        food.protein = OFJNumericInput.parse(protein) ?? food.protein
        food.carbs = OFJNumericInput.parse(carbs) ?? food.carbs
        food.fat = OFJNumericInput.parse(fat) ?? food.fat
    }
}

struct FoodTemplateInspector: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Bindable var selection: FoodBankSelection
    let food: SavedFood
    @Bindable var draft: FoodTemplateDraft
    /// False when the open food no longer matches the search or filter.
    let isInResults: Bool
    let showsClose: Bool
    let onLog: () -> Void
    let onEditAll: () -> Void
    let onToggleShelf: () -> Void
    let onToggleArchive: () -> Void
    /// Moves the selection through the current results (⌥⌘↑ / ⌥⌘↓).
    let onStep: (Int) -> Void

    var body: some View {
        OFJInspectorPane(identifier: "food-bank.inspector") {
            VStack(alignment: .leading, spacing: OFJSpace.s16) {
                header
                logCard
                if food.kind == .single {
                    templateCard
                } else {
                    builtFoodCard
                }
                manageCard
            }
        } bar: {
            if food.kind == .single {
                saveBar
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: OFJSpace.s12) {
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                if let brand = food.brand, !brand.isEmpty {
                    Text(brand).font(.subheadline).foregroundStyle(.secondary)
                }
                // "(on shelf)" is display-only; the stored name is unchanged.
                let suffix = Text("(on shelf)").font(.subheadline).foregroundStyle(.secondary)
                let name = Text(verbatim: food.name)
                (food.isOnShelf ? Text("\(name) \(suffix)") : name)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: OFJSpace.s6) {
                    Text(kindLabel)
                    Text("·")
                    Text("Last used \(food.lastUsedAt.formatted(.relative(presentation: .named)))")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !isInResults {
                    Label("Not in the current results", systemImage: "line.3.horizontal.decrease.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("food-bank.inspector.filtered")
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: OFJSpace.s4) {
                Button { onStep(-1) } label: { Image(systemName: "chevron.up") }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .accessibilityLabel("Previous food")
                Button { onStep(1) } label: { Image(systemName: "chevron.down") }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .accessibilityLabel("Next food")
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            if showsClose {
                Button { selection.clear() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .controlSize(.small)
                    .accessibilityLabel("Close food")
                    .accessibilityIdentifier("food-bank.inspector.close")
            }
        }
    }

    private var kindLabel: String {
        switch food.kind {
        case .single: "Saved food"
        case .composite: "Composite"
        case .calculator: "Nutrition calculator"
        }
    }

    /// Logging a serving never edits the template.
    private var logCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(Int(food.calories))")
                    .font(OFJType.nutritionDisplay)
                Text("kcal per \(food.servingSize ?? "serving")")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                FoodMacroPill(protein: food.protein, carbs: food.carbs, fat: food.fat)
            }
            Button(action: onLog) {
                Label(food.kind == .calculator ? "Build and Log…" : "Log a Serving…", systemImage: "plus.circle.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("food-bank.inspector.log")
            .accessibilityHint("Opens Log Food for today's journal. The saved food is not changed.")
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    private var templateCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                Text("Edit template")
                    .font(.headline)
                Text("Changes apply to future logs. Entries already in your journal keep their values.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            field("Name", text: $draft.name, identifier: "food-bank.inspector.name")
            field("Brand", text: $draft.brand, identifier: "food-bank.inspector.brand")
            field("Serving", text: $draft.servingSize, identifier: "food-bank.inspector.serving")
            Divider()
            numberField("Calories", "kcal", text: $draft.calories, color: OFJColor.calories)
            numberField("Protein", "g", text: $draft.protein, color: OFJColor.journalProtein)
            numberField("Carbs", "g", text: $draft.carbs, color: OFJColor.journalCarbohydrates)
            numberField("Fat", "g", text: $draft.fat, color: OFJColor.journalFat)
            if food.micronutrients.isEmpty {
                Label("No micronutrients recorded", systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    private var builtFoodCard: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Text(food.kind == .calculator ? "Calculator" : "Composite recipe")
                .font(.headline)
            Text(food.kind == .calculator
                 ? "\(food.calculatorIngredients.count) ingredients with selectable portions."
                 : "\(food.compositeIngredients.count) ingredient snapshots. Editing changes future logs only.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            OFJPaneActionButton(title: food.kind == .calculator ? "Edit Calculator…" : "Edit Composite…",
                                systemImage: "pencil", identifier: "food-bank.inspector.edit-built", action: onEditAll)
        }
        .padding(OFJSpace.s16)
        .background(.background, in: .rect(cornerRadius: OFJRadius.card))
    }

    private var manageCard: some View {
        VStack(spacing: OFJSpace.s8) {
            if food.kind == .single {
                OFJPaneActionButton(title: "All Nutrients and Delete…", systemImage: "list.bullet.rectangle",
                                    identifier: "food-bank.inspector.edit-all", action: onEditAll)
                    .disabled(draft.isDirty)
            }
            OFJPaneActionButton(title: food.isOnShelf ? "Remove from Shelf" : "Add to Shelf",
                                systemImage: food.isOnShelf ? "cabinet.fill" : "cabinet", tint: .orange,
                                identifier: "food-bank.inspector.shelf", action: onToggleShelf)
            OFJPaneActionButton(title: food.isArchivedInFoodBank ? "Unarchive" : "Archive",
                                systemImage: food.isArchivedInFoodBank ? "tray.and.arrow.up" : "archivebox",
                                tint: .secondary, identifier: "food-bank.inspector.archive", action: onToggleArchive)
        }
    }

    private var saveBar: some View {
        HStack(spacing: OFJSpace.s12) {
            Button("Revert") { selection.revert(food) }
                .keyboardShortcut(.cancelAction)
                .disabled(!draft.isDirty)
                .accessibilityIdentifier("food-bank.inspector.revert")
            Spacer()
            Button {
                selection.save(food, context: modelContext, mirror: tursoMirror)
            } label: {
                Text("Save Template").font(.headline).padding(.horizontal, OFJSpace.s8)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!draft.isDirty || !draft.isValid)
            .accessibilityIdentifier("food-bank.inspector.save")
        }
        .padding(.horizontal, OFJSpace.s20)
        .padding(.vertical, OFJSpace.s12)
        .background(.bar)
    }

    private func field(_ label: String, text: Binding<String>, identifier: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary).frame(width: 76, alignment: .leading)
            TextField(label, text: text)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier(identifier)
        }
    }

    private func numberField(_ label: String, _ unit: String, text: Binding<String>, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(label)
            Spacer()
            OFJNumericTextField(placeholder: "0", text: text, textAlignment: .right,
                                accessibilityIdentifier: "food-bank.inspector.\(label.lowercased())")
                .frame(width: 90, height: 34)
                .padding(.horizontal, OFJSpace.s6)
                .background(Color.secondary.opacity(0.10), in: .rect(cornerRadius: OFJRadius.badge))
                .accessibilityLabel("\(label), \(unit)")
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }
}

/// Wide-window empty state: offers the Food Bank's own add actions.
struct FoodBankInspectorEmptyState: View {
    let count: Int
    let onAdd: (FoodBankAddSheet) -> Void

    var body: some View {
        OFJInspectorPane(identifier: "food-bank.inspector.empty") {
            VStack(alignment: .leading, spacing: OFJSpace.s16) {
                VStack(alignment: .leading, spacing: OFJSpace.s6) {
                    Image(systemName: "refrigerator").font(.title2).foregroundStyle(.secondary)
                    Text(count == 0 ? "No saved foods yet" : "Select a food")
                        .font(.title3.weight(.semibold))
                    Text("Open a saved food here to log a serving or edit its template while your search stays in view.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                OFJPaneActionButton(title: "Manual Entry", systemImage: "square.and.pencil", tint: .green) { onAdd(.manualEntry) }
                OFJPaneActionButton(title: "Search Open Food Facts", systemImage: "globe.americas") { onAdd(.openFoodFacts) }
                OFJPaneActionButton(title: "Composite Food", systemImage: "square.stack.3d.up", tint: .purple) { onAdd(.compositeFood) }
                OFJPaneActionButton(title: "Archive", systemImage: "archivebox", tint: .secondary) { onAdd(.archive) }
            }
        }
    }
}
