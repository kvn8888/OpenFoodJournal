// OpenFoodJournal — FoodBankArchiveView
// Browses Food Bank items hidden from the main active list.
// Archive is cosmetic only: foods remain searchable and can still be logged.
// AGPL-3.0 License

import SwiftUI
import SwiftData

struct FoodBankArchiveView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(TursoMirrorService.self) private var tursoMirror

    let logDate: Date

    @Query(sort: [SortDescriptor(\SavedFood.lastUsedAt, order: .reverse), SortDescriptor(\SavedFood.id)])
    private var allFoods: [SavedFood]

    @State private var searchText = ""
    @State private var selectedFood: SavedFood?
    @State private var foodToEdit: SavedFood?

    private func archivedFoods(for query: FoodBankSearchQuery) -> [SavedFood] {
        allFoods.filter { food in
            query.includes(isArchived: food.isArchivedInFoodBank, in: .archive)
                && query.matches(name: food.name, brand: food.brand)
        }
    }

    var body: some View {
        let query = FoodBankSearchQuery(searchText)
        let foods = archivedFoods(for: query)

        NavigationStack {
            Group {
                if foods.isEmpty {
                    emptyState(isSearching: !query.isEmpty)
                } else {
                    archiveList(foods: foods, isSearching: !query.isEmpty)
                }
            }
            .navigationTitle("Archive")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "Search archived foods")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(item: $selectedFood) { food in
                if food.kind == .calculator {
                    NutritionCalculatorBuildView(calculator: food, logDate: logDate)
                } else {
                    LogFoodSheet(food: food, logDate: logDate)
                }
            }
            .sheet(item: $foodToEdit) { food in
                if food.kind == .calculator {
                    NutritionCalculatorEditorView(calculator: food)
                } else if food.kind == .composite {
                    CompositeFoodBuilderView(food: food)
                } else {
                    LogFoodSheet(food: food, logDate: logDate, startsEditing: true)
                }
            }
        }
    }

    private func archiveList(foods: [SavedFood], isSearching: Bool) -> some View {
        List {
            Text("\(foods.count) archived food\(foods.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
                .listRowBackground(Color.clear)

            ForEach(foods) { food in
                Button {
                    selectedFood = food
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        SavedFoodRowView(food: food, isSearchResult: isSearching)
                        archiveStatusLine(for: food)
                    }
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button {
                        restore(food)
                    } label: {
                        Label("Unarchive", systemImage: "tray.and.arrow.up")
                    }
                    .tint(.green)

                    Button {
                        foodToEdit = food
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .tint(.blue)
                }
                .swipeActions(edge: .leading) {
                    Button {
                        selectedFood = food
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                    .tint(.green)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func emptyState(isSearching: Bool) -> some View {
        ContentUnavailableView {
            Label(isSearching ? "No Results" : "No Archived Foods", systemImage: isSearching ? "magnifyingglass" : "archivebox")
        } description: {
            Text(!isSearching
                ? "Foods you have not logged in over two weeks will appear here automatically."
                : "Try a different food name or brand.")
        }
    }

    @ViewBuilder
    private func archiveStatusLine(for food: SavedFood) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "archivebox")
            Text(archiveStatusText(for: food))
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.leading, 56)
    }

    private func archiveStatusText(for food: SavedFood) -> String {
        if food.archivedAt != nil {
            return "Archived manually"
        }

        return "Auto archived: last logged \(food.lastUsedAt.formatted(date: .abbreviated, time: .omitted))"
    }

    private func restore(_ food: SavedFood) {
        food.restoreFromFoodBankArchive()
        try? modelContext.save()
        tursoMirror.scheduleMirror(reason: "food_bank_restore")
    }
}
