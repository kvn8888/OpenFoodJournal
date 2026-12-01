// Local presentation preference; persisted food entities and protocol IDs never change.
import Foundation
import SwiftUI

enum FoodCollectionName: Equatable {
    case savedFoods
    case pantry

    static let usePantryKey = "appearance.usePantryName"
    static let defaultUsePantry = false

    init(usePantry: Bool) { self = usePantry ? .pantry : .savedFoods }

    static func stored(in defaults: UserDefaults = .standard) -> Self {
        Self(usePantry: defaults.bool(forKey: usePantryKey))
    }

    var title: String { self == .pantry ? "Pantry" : "Saved Foods" }
    var searchPrompt: String { self == .pantry ? "Search pantry" : "Search saved foods" }
    var emptyTitle: String { self == .pantry ? "Pantry is empty" : "No Saved Foods" }
    var fromTitle: String { "From \(title)" }
}

extension EnvironmentValues {
    @Entry var foodCollectionName: FoodCollectionName = .savedFoods
}
