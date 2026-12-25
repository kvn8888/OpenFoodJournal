// Macros — Food Journaling App
// AGPL-3.0 License

import SwiftUI

struct MealSectionView: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(\.ofjAccentTheme) private var accentTheme
    @State private var foodBankMessage: String?
    let mealType: MealType
    let entries: [NutritionEntry]
    /// Briefly true after the iPad overview jumps to this meal.
    var isHighlighted = false
    let onSelect: (NutritionEntry) -> Void
    let onDelete: (NutritionEntry) -> Void

    private var totalCalories: Double {
        entries.reduce(0) { $0 + $1.calories }
    }

    var body: some View {
        // Only render section if there are entries
        if !entries.isEmpty {
            Section {
                ForEach(entries) { entry in
                    JournalEntryButton(entry: entry, onSelect: onSelect, onDelete: onDelete)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                        .listRowBackground(Color.clear)
                    // Swipe left (trailing) — Delete action (moved here from EntryRowView
                    // to avoid double swipeActions registration which causes gesture lag)
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) {
                            onDelete(entry)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        // Keep the destructive action red even under an app accent.
                        .tint(.red)
                    }
                    // Swipe right (leading) — Edit shortcut, same as tapping the row
                    .swipeActions(edge: .leading) {
                        Button {
                            onSelect(entry)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(accentTheme.accentColor)
                        Button {
                            saveToFoodBank(entry)
                        } label: {
                            Label("Save Food", systemImage: "tray.and.arrow.down")
                        }
                        .tint(.green)
                    }

                }
            } header: {
                HStack {
                    Label(mealType.rawValue, systemImage: mealType.systemImage)
                        .font(.headline)
                        .fontWeight(.semibold)
                        .foregroundStyle(isHighlighted ? Color.accentColor : .secondary)
                        .textCase(nil)
                    Spacer()
                    Text("\(Int(totalCalories)) kcal")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .ofjNumericTextTransition(value: totalCalories)
                }
                .padding(.vertical, isHighlighted ? OFJSpace.s4 : 0)
                .padding(.horizontal, isHighlighted ? OFJSpace.s8 : 0)
                .background {
                    if isHighlighted {
                        Capsule().fill(Color.accentColor.opacity(0.12))
                    }
                }
                .accessibilityAddTraits(.isHeader)
            }
            .alert(foodCollectionName.title, isPresented: Binding(
                get: { foodBankMessage != nil },
                set: { if !$0 { foodBankMessage = nil } }
            )) {
                Button("OK", role: .cancel) { foodBankMessage = nil }
            } message: {
                Text(foodBankMessage ?? "")
            }
        }
    }

    private func saveToFoodBank(_ entry: NutritionEntry) {
        switch nutritionStore.saveJournalEntryToFoodBank(entry) {
        case .saved(let food):
            foodBankMessage = "Saved \(food.name) as a reusable copy of this logged portion. The journal entry is unchanged."
        case .alreadySaved(let food):
            foodBankMessage = "This entry is already saved as \(food.name). No duplicate was created."
        case .failed:
            foodBankMessage = "Could not save this food. Please try again."
        }
    }
}


/// Tap and long-press behavior shared by Journal and History. Swipe actions
/// intentionally live ONLY in MealSectionView, the Journal's List wrapper.
struct JournalEntryButton: View {
    let entry: NutritionEntry
    let onSelect: (NutritionEntry) -> Void
    let onDelete: (NutritionEntry) -> Void

    var body: some View {
        Button { onSelect(entry) } label: {
            EntryRowView(entry: entry, onDelete: { onDelete(entry) })
        }
        .buttonStyle(.plain)
        // Hiding the List's overall background is not enough: each row otherwise
        // paints an opaque system fill over the selected-day gradient.
        .listRowBackground(Color.clear)
        // Use the native preview of this actual row, like Saved Foods.
        .modifier(JournalEntryMenu(entry: entry, onSelect: onSelect, onDelete: onDelete))
    }
}

/// The long-press menu for a logged food, shared by rows and large pictures.
struct JournalEntryMenu: ViewModifier {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(NutritionStore.self) private var nutritionStore
    @State private var foodBankMessage: String?
    let entry: NutritionEntry
    let onSelect: (NutritionEntry) -> Void
    let onDelete: (NutritionEntry) -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { onSelect(entry) } label: { Label("Edit", systemImage: "pencil") }
            Button {
                switch nutritionStore.saveJournalEntryToFoodBank(entry) {
                case .saved(let food): foodBankMessage = "Saved \(food.name) to \(foodCollectionName.title)."
                case .alreadySaved(let food): foodBankMessage = "\(food.name) is already saved. No duplicate was created."
                case .failed: foodBankMessage = "Could not save this food. Please try again."
                }
            } label: { Label("Save Food", systemImage: "tray.and.arrow.down") }
            Button {} label: {
                Label("\(Int(entry.calories)) kcal • P\(Int(entry.protein))g C\(Int(entry.carbs))g F\(Int(entry.fat))g", systemImage: "info.circle")
            }.disabled(true)
            Divider()
            Button(role: .destructive) { onDelete(entry) } label: { Label("Delete", systemImage: "trash") }
        }
        .alert(foodCollectionName.title, isPresented: Binding(
            get: { foodBankMessage != nil }, set: { if !$0 { foodBankMessage = nil } }
        )) {
            Button("OK", role: .cancel) { foodBankMessage = nil }
        } message: { Text(foodBankMessage ?? "") }
    }
}

#Preview {
    List {
        MealSectionView(
            mealType: .breakfast,
            entries: Array(NutritionEntry.samples.prefix(2)),
            onSelect: { _ in },
            onDelete: { _ in }
        )
        MealSectionView(
            mealType: .lunch,
            entries: [NutritionEntry.samples[2]],
            onSelect: { _ in },
            onDelete: { _ in }
        )
    }
}
