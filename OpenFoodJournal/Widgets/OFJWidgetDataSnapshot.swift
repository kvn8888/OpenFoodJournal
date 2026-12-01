// OpenFoodJournal — bounded, read-only widget presentation contract
// AGPL-3.0 License

import Foundation

/// Only Preview has a registered group. No other binary may resolve or publish
/// this group's files, and the group never contains a SwiftData model store.
nonisolated enum OFJWidgetDataChannel {
    static let previewGroup = "group.k3vnc.OpenFoodJournal.preview.widgets"
    static var groupIdentifier: String? {
        #if PREVIEW
        previewGroup
        #else
        nil
        #endif
    }
    static let fileName = "journal-widget-summary-v1.json"
    static let maxBytes = 64 * 1024

    static func directory() -> URL? {
        guard let groupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupIdentifier)
    }
}

nonisolated enum OFJWidgetMetric: String, CaseIterable, Codable, Identifiable, Sendable {
    case energy, protein, carbohydrates, fat, fiber, sodium, calcium, iron, potassium, magnesium, vitaminC
    var id: String { rawValue }

    var journalID: String {
        switch self {
        case .energy: "macro:calories"
        case .protein: "macro:protein"
        case .carbohydrates: "macro:carbs"
        case .fat: "macro:fat"
        case .vitaminC: "vitamin_c"
        default: rawValue
        }
    }

    var title: String {
        switch self {
        case .energy: "Energy"
        case .protein: "Protein"
        case .carbohydrates: "Carbohydrates"
        case .fat: "Fat"
        case .fiber: "Fiber"
        case .sodium: "Sodium"
        case .calcium: "Calcium"
        case .iron: "Iron"
        case .potassium: "Potassium"
        case .magnesium: "Magnesium"
        case .vitaminC: "Vitamin C"
        }
    }

    var shortTitle: String { self == .carbohydrates ? "Carbs" : title }

    var unit: String {
        switch self {
        case .energy: "kcal"
        case .protein, .carbohydrates, .fat, .fiber: "g"
        default: "mg"
        }
    }
}

nonisolated enum OFJWidgetMeal: String, CaseIterable, Codable, Identifiable, Sendable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var symbol: String {
        switch self {
        case .breakfast: "sunrise"
        case .lunch: "sun.max"
        case .dinner: "moon.stars"
        case .snack: "leaf"
        }
    }
}

/// Coverage is explicit: a micronutrient missing from a logged food is
/// unknown, not a measured zero. Only canonical compatible units are copied.
nonisolated struct OFJWidgetReading: Codable, Equatable, Sendable {
    let amount: Double
    let coveredEntries: Int
}

nonisolated struct OFJWidgetDay: Codable, Equatable, Sendable, Identifiable {
    let date: Date
    let entryCount: Int
    let meals: [String: Int]
    let readings: [String: OFJWidgetReading]

    var id: Date { date }
    func reading(_ metric: OFJWidgetMetric) -> OFJWidgetReading? { readings[metric.rawValue] }
    func count(_ meal: OFJWidgetMeal) -> Int { meals[meal.rawValue] ?? 0 }
}

nonisolated struct OFJWidgetDataSnapshot: Codable, Equatable, Sendable {
    static let schemaVersion = 1
    static let lifetime: TimeInterval = 8 * 60 * 60
    static let daysCount = 7
    static let channel = "preview"

    let version: Int
    let lane: String
    let publishedAt: Date
    let timeZoneIdentifier: String
    let days: [OFJWidgetDay]

    init(publishedAt: Date, calendar: Calendar, days: [OFJWidgetDay]) {
        version = Self.schemaVersion
        lane = Self.channel
        self.publishedAt = publishedAt
        self.timeZoneIdentifier = calendar.timeZone.identifier
        self.days = days
    }

    var today: OFJWidgetDay? { days.last }

    /// Fail closed on wrong version, malformed bounds or unsupported fields.
    /// Counts and values are finite and nonnegative; a missing metric never
    /// becomes a zero. Validate chronology in the publishing timezone.
    func isValid(calendar: Calendar = .autoupdatingCurrent) -> Bool {
        guard version == Self.schemaVersion, lane == Self.channel,
              timeZoneIdentifier == calendar.timeZone.identifier,
              publishedAt.timeIntervalSince1970.isFinite,
              days.count == Self.daysCount,
              let today,
              calendar.isDate(today.date, inSameDayAs: publishedAt) else { return false }
        let expected = Self.localDays(ending: publishedAt, calendar: calendar)
        guard days.map(\.date) == expected else { return false }
        let mealsAllowed = Set(OFJWidgetMeal.allCases.map(\.rawValue))
        let metricsAllowed = Set(OFJWidgetMetric.allCases.map(\.rawValue))
        return days.allSatisfy { day in
            guard day.entryCount >= 0, day.entryCount <= 100_000,
                  Set(day.meals.keys).isSubset(of: mealsAllowed),
                  Set(day.readings.keys).isSubset(of: metricsAllowed),
                  day.meals.values.allSatisfy({ $0 >= 0 && $0 <= day.entryCount }),
                  day.meals.values.reduce(0, +) == day.entryCount else { return false }
            return day.readings.values.allSatisfy {
                $0.amount.isFinite && $0.amount >= 0 && $0.coveredEntries > 0
                    && $0.coveredEntries <= day.entryCount
            }
        }
    }

    static func localDays(ending date: Date, calendar: Calendar) -> [Date] {
        let day = calendar.startOfDay(for: date)
        return (-6...0).compactMap {
            calendar.date(byAdding: .day, value: $0, to: day).map { calendar.startOfDay(for: $0) }
        }
    }

    func expiry(calendar: Calendar = .autoupdatingCurrent) -> Date {
        let nextDay = calendar.dateInterval(of: .day, for: publishedAt)?.end
            ?? publishedAt.addingTimeInterval(Self.lifetime)
        return min(nextDay, publishedAt.addingTimeInterval(Self.lifetime))
    }
}

nonisolated enum OFJWidgetDataState: Equatable, Sendable {
    case notEnabled, unavailable, stale, fresh(OFJWidgetDataSnapshot)

    static func evaluate(_ snapshot: OFJWidgetDataSnapshot, now: Date, calendar: Calendar = .autoupdatingCurrent) -> Self {
        if snapshot.timeZoneIdentifier != calendar.timeZone.identifier { return .stale }
        guard snapshot.isValid(calendar: calendar), snapshot.publishedAt <= now else { return .unavailable }
        guard now < snapshot.expiry(calendar: calendar) else { return .stale }
        return .fresh(snapshot)
    }

    /// The extension's only data access: read one bounded protected file.
    /// There is no model, network, defaults, keychain, or HealthKit access.
    static func read(directory: URL?, now: Date = .now, calendar: Calendar = .autoupdatingCurrent) -> Self {
        guard let directory else { return .unavailable }
        let url = directory.appendingPathComponent(OFJWidgetDataChannel.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return .notEnabled }
        do {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                  size > 0, size <= OFJWidgetDataChannel.maxBytes else { return .unavailable }
            let bytes = try Data(contentsOf: url)
            guard bytes.count <= OFJWidgetDataChannel.maxBytes else { return .unavailable }
            let snapshot = try JSONDecoder().decode(OFJWidgetDataSnapshot.self, from: bytes)
            return evaluate(snapshot, now: now, calendar: calendar)
        } catch {
            // A protected file while locked, malformed file or read error is
            // unavailable, not an empty journal.
            return .unavailable
        }
    }
}

nonisolated enum OFJWidgetDataLayout: String, CaseIterable, Codable, Identifiable, Sendable {
    case activity, overview, nutrient, meals, history
    var id: String { rawValue }
    var title: String {
        switch self {
        case .activity: "Journal activity"
        case .overview: "Recorded nutrients"
        case .nutrient: "Focused nutrient"
        case .meals: "Meal entries"
        case .history: "Seven-day history"
        }
    }
}

nonisolated struct OFJWidgetDataSelection: Equatable, Sendable {
    var layout: OFJWidgetDataLayout = .activity
    var nutrient: OFJWidgetMetric = .protein
    var includeEnergy = false
    var includeProtein = true
    var includeCarbohydrates = true
    var includeFat = true
    var includeFiber = true

    var overviewMetrics: [OFJWidgetMetric] {
        var metrics: [OFJWidgetMetric] = []
        if includeEnergy { metrics.append(.energy) }
        if includeProtein { metrics.append(.protein) }
        if includeCarbohydrates { metrics.append(.carbohydrates) }
        if includeFat { metrics.append(.fat) }
        if includeFiber { metrics.append(.fiber) }
        return metrics
    }
}

extension OFJWidgetDataSnapshot {
    /// Only for visibly labeled demo/artwork; never written to the shared
    /// container or returned by the extension's live provider.
    static func artworkFixture(calendar: Calendar) -> OFJWidgetDataSnapshot {
        let now = OFJWidgetCalendar.galleryDate
        let dates = localDays(ending: now, calendar: calendar)
        let days = dates.enumerated().map { index, date -> OFJWidgetDay in
            if index == 2 { return OFJWidgetDay(date: date, entryCount: 0, meals: [:], readings: [:]) }
            let count = 4 + index % 2
            let readings: [String: OFJWidgetReading] = [
                "energy": .init(amount: 1950 + Double(index) * 40, coveredEntries: count),
                "protein": .init(amount: 84 + Double(index) * 3, coveredEntries: count),
                "carbohydrates": .init(amount: 240 + Double(index) * 9, coveredEntries: count),
                "fat": .init(amount: 70 + Double(index), coveredEntries: count),
                "fiber": .init(amount: 25 + Double(index), coveredEntries: 3),
                "iron": .init(amount: 12 + Double(index), coveredEntries: 2)
            ]
            return .init(date: date, entryCount: count,
                         meals: ["breakfast": 2, "lunch": 1, "dinner": 1, "snack": count - 4],
                         readings: readings)
        }
        return .init(publishedAt: now, calendar: calendar, days: days)
    }
}
