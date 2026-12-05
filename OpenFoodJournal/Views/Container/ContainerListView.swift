// OpenFoodJournal — ContainerListView
// Shows all tracked containers (active and completed).
// Active containers show "Enter Final Weight" action.
// Completed containers show the consumed nutrition summary.
// AGPL-3.0 License

import SwiftUI
import SwiftData

struct ContainerListView: View {
    // ── SwiftData Queries ─────────────────────────────────────────
    // Active containers sorted by most recently started
    @Query(
        filter: #Predicate<TrackedContainer> { $0.finalWeight == nil },
        sort: \TrackedContainer.startDate,
        order: .reverse
    )
    private var activeContainers: [TrackedContainer]

    // Completed containers sorted by completion date
    @Query(
        filter: #Predicate<TrackedContainer> { $0.finalWeight != nil },
        sort: \TrackedContainer.completedDate,
        order: .reverse
    )
    private var completedContainers: [TrackedContainer]

    @Query(sort: \SavedFood.name) private var savedFoods: [SavedFood]

    // ── Environment ───────────────────────────────────────────────
    @Environment(\.modelContext) private var modelContext
    @Environment(TursoMirrorService.self) private var tursoMirror

    /// Date to log completed container nutrition to
    var logDate: Date = .now

    // ── State ─────────────────────────────────────────────────────
    @State private var presentedSheet: ContainerListSheet?
    @State private var showMissingFoodAlert = false

    var body: some View {
        NavigationStack {
            Group {
                if activeContainers.isEmpty && completedContainers.isEmpty {
                    emptyState
                } else {
                    containerList
                }
            }
            .navigationTitle("Containers")
            .ofjBottomBar(legacyBackground: Color(uiColor: .systemBackground)) {
                Button("Start Tracking") {
                    presentedSheet = .newContainer(nil)
                }
                .buttonStyle(OFJPrimaryPillButtonStyle())
                .accessibilityIdentifier("container.start")
                .padding()
            }
            .sheet(item: $presentedSheet) { sheet in
                switch sheet {
                case .complete(let container):
                    CompleteContainerSheet(container: container, logDate: logDate)
                case .newContainer(let food):
                    NewContainerSheet(preselectedFood: food, logDate: logDate)
                }
            }
            .alert("Food No Longer Available", isPresented: $showMissingFoodAlert) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("This container’s saved food was removed. Save the food again before starting another container.")
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Container List

    private var containerList: some View {
        List {
            // Active containers section
            if !activeContainers.isEmpty {
                Section("Active") {
                    ForEach(activeContainers) { container in
                        FoodSummaryRowView(
                            summary: FoodRowPresentation(container: container),
                            iconFood: linkedFood(for: container)
                        ) {
                            Button("Weigh") {
                                presentedSheet = .complete(container)
                            }
                            .buttonStyle(.bordered)
                            .tint(.blue)
                            .accessibilityIdentifier("container.weigh.\(container.id.uuidString)")
                        }
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            modelContext.delete(activeContainers[index])
                        }
                        try? modelContext.save()
                        tursoMirror.scheduleMirror(reason: "container_deleted")
                    }
                }
            }

            // Completed containers section
            if !completedContainers.isEmpty {
                Section("Completed") {
                    ForEach(completedContainers) { container in
                        Button {
                            startAnotherContainer(from: container)
                        } label: {
                            let summary = FoodRowPresentation(container: container)
                            FoodSummaryRowView(summary: summary, iconFood: linkedFood(for: container)) {
                                FoodRowTrailingSummary(summary: summary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Starts tracking another container of this food")
                        .accessibilityIdentifier("container.completed.\(container.id.uuidString)")
                    }
                    .onDelete { indexSet in
                        for index in indexSet {
                            modelContext.delete(completedContainers[index])
                        }
                        try? modelContext.save()
                        tursoMirror.scheduleMirror(reason: "container_deleted")
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    // MARK: - Empty State

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Tracked Containers", systemImage: "scalemass")
        } description: {
            Text("Track a food container to measure consumption by weight over time.")
        }
    }

    private func linkedFood(for container: TrackedContainer) -> SavedFood? {
        guard let foodID = container.savedFoodID else { return nil }
        return savedFoods.first(where: { $0.id == foodID })
    }

    private func startAnotherContainer(from container: TrackedContainer) {
        guard let food = linkedFood(for: container) else {
            showMissingFoodAlert = true
            return
        }
        presentedSheet = .newContainer(food)
    }
}

private enum ContainerListSheet: Identifiable {
    case complete(TrackedContainer)
    case newContainer(SavedFood?)

    var id: String {
        switch self {
        case .complete(let container):
            "complete-\(container.id)"
        case .newContainer(let food):
            "new-\(food?.id.uuidString ?? "picker")"
        }
    }
}
