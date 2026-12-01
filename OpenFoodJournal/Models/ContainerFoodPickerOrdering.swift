// Keep container shortcut recency separate from the global Saved Foods list.
import Foundation

enum ContainerFoodPickerOrdering {
    static func allFoods(_ foods: [SavedFood], searchText: String) -> [SavedFood] {
        foods.filter { searchText.isEmpty || $0.name.localizedCaseInsensitiveContains(searchText) }
            .sorted { SavedFood.isMoreRecentlyUsed($0, $1) }
    }

    static func recentFoods(_ foods: [SavedFood], containers: [TrackedContainer], limit: Int = 8) -> [SavedFood] {
        var mostRecent: [UUID: Date] = [:]
        for container in containers {
            guard let id = container.savedFoodID else { continue }
            let activity = max(container.startDate, container.completedDate ?? container.startDate)
            if mostRecent[id].map({ activity > $0 }) ?? true {
                mostRecent[id] = activity
            }
        }
        let ranked = foods.filter { mostRecent[$0.id] != nil }.sorted { lhs, rhs in
            guard let lhsDate = mostRecent[lhs.id], let rhsDate = mostRecent[rhs.id] else {
                return false
            }
            if lhsDate != rhsDate { return lhsDate > rhsDate }
            return lhs.id.uuidString < rhs.id.uuidString
        }
        var seen = Set<UUID>()
        return Array(ranked.filter { seen.insert($0.id).inserted }.prefix(max(0, limit)))
    }
}
