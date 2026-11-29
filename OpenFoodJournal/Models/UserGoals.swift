// Macros — Food Journaling App
// AGPL-3.0 License

import Foundation
import Observation
import SwiftUI

@Observable
@MainActor
final class UserGoals {
    private let defaults: UserDefaults
    private static let microKey = "goals.micronutrientOverrides"
    private(set) var micronutrientOverrides: [String: Double]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        micronutrientOverrides = Self.validOverrides(defaults.dictionary(forKey: Self.microKey) as? [String: Double] ?? [:])
    }

    func target(for nutrient: KnownMicronutrient) -> Double {
        micronutrientOverrides[nutrient.id] ?? nutrient.dailyValue
    }

    func setTarget(_ value: Double?, for nutrient: KnownMicronutrient) {
        if let value, !(value.isFinite && value > 0) { return }
        var updated = micronutrientOverrides
        updated[nutrient.id] = value
        replaceMicronutrientOverrides(updated)
    }

    func replaceMicronutrientOverrides(_ values: [String: Double]) {
        micronutrientOverrides = Self.validOverrides(values)
        defaults.set(micronutrientOverrides, forKey: Self.microKey)
    }

    private static func validOverrides(_ values: [String: Double]) -> [String: Double] {
        values.filter { KnownMicronutrients.byID[$0.key] != nil && $0.value.isFinite && $0.value > 0 }
    }

    // @AppStorage conflicts with @Observable — must be @ObservationIgnored
    @ObservationIgnored @AppStorage("goals.calories") var dailyCalories: Double = 2000
    @ObservationIgnored @AppStorage("goals.protein") var dailyProtein: Double = 150
    @ObservationIgnored @AppStorage("goals.carbs") var dailyCarbs: Double = 200
    @ObservationIgnored @AppStorage("goals.fat") var dailyFat: Double = 65
}
