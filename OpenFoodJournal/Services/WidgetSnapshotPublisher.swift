// OpenFoodJournal — opt-in, private local widget publication
// AGPL-3.0 License

import Foundation
import SwiftData
import Observation
import WidgetKit

/// App-only snapshot creation using the same canonical unit conversion and
/// UUID de-duplication as History. No meal names, IDs, photos, prompts, goals,
/// HealthKit values or raw entries are exported to the App Group.
@MainActor
enum WidgetSnapshotBuilder {
    static func make(logs: [DailyLog], now: Date, calendar: Calendar) -> OFJWidgetDataSnapshot {
        let analytics = NutritionAnalytics(logs: logs, calendar: calendar)
        let days = OFJWidgetDataSnapshot.localDays(ending: now, calendar: calendar).map { date -> OFJWidgetDay in
            let entries = analytics.entries(on: date)
            var meals: [String: Int] = [:]
            var coverage: [String: Int] = [:]
            for entry in entries {
                if let meal = OFJWidgetMeal(rawValue: entry.mealType.rawValue.lowercased()) {
                    meals[meal.rawValue, default: 0] += 1
                }
                for (metric, value) in [(OFJWidgetMetric.energy, entry.calories), (.protein, entry.protein),
                                        (.carbohydrates, entry.carbs), (.fat, entry.fat)]
                    where value.isFinite && value >= 0 {
                    coverage[metric.rawValue, default: 0] += 1
                }
                for (metric, value) in NutritionAnalytics.micros(in: entry) where value.isFinite && value >= 0 {
                    guard let supported = OFJWidgetMetric.allCases.first(where: { $0.journalID == metric.id }) else { continue }
                    coverage[supported.rawValue, default: 0] += 1
                }
            }
            var readings: [String: OFJWidgetReading] = [:]
            for metric in OFJWidgetMetric.allCases {
                guard let amount = analytics.valuesByDate[date]?[metric.journalID],
                      amount.isFinite, amount >= 0, let covered = coverage[metric.rawValue], covered > 0
                else { continue }
                readings[metric.rawValue] = .init(amount: amount, coveredEntries: covered)
            }
            return .init(date: date, entryCount: entries.count, meals: meals, readings: readings)
        }
        return .init(publishedAt: now, calendar: calendar, days: days)
    }
}

@MainActor
@Observable
final class WidgetSnapshotPublisher {
    static let enabledKey = "widgets.shareJournalSummary.v1"
    enum Status: Equatable { case disabled, unavailable, published(Date) }

    private(set) var enabled: Bool
    private(set) var status: Status = .disabled

    @ObservationIgnored private let modelContext: ModelContext
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let directory: () -> URL?
    @ObservationIgnored private let reload: () -> Void
    @ObservationIgnored private let supported: Bool
    @ObservationIgnored private var pending: Task<Void, Never>?

    init(
        modelContext: ModelContext,
        supported: Bool,
        defaults: UserDefaults = .standard,
        directory: @escaping () -> URL? = OFJWidgetDataChannel.directory,
        reload: @escaping () -> Void = {
            for family in ["small", "medium", "large"] {
                WidgetCenter.shared.reloadTimelines(ofKind: "ofj.data.\(family)")
            }
        }
    ) {
        self.modelContext = modelContext
        self.supported = supported
        self.defaults = defaults
        self.directory = directory
        self.reload = reload
        self.enabled = supported && defaults.bool(forKey: Self.enabledKey)
    }

    func setEnabled(_ enabled: Bool) {
        guard supported else { return }
        self.enabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        pending?.cancel()
        if enabled { publish() }
        else { revoke() }
    }

    /// Refresh is coalesced so a sequence of autosaves only publishes once.
    /// Foreground, successful context saves and significant local time changes
    /// use this same boundary. No background job or network is started.
    func refresh() {
        guard supported else { return }
        if !enabled {
            revoke()
            return
        }
        pending?.cancel()
        pending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.publish()
        }
    }

    func publish(now: Date = .now, calendar: Calendar = .autoupdatingCurrent) {
        guard supported, enabled else { return }
        guard let directory = directory() else { status = .unavailable; reload(); return }
        let url = directory.appendingPathComponent(OFJWidgetDataChannel.fileName)
        do {
            guard let start = OFJWidgetDataSnapshot.localDays(ending: now, calendar: calendar).first,
                  let end = calendar.dateInterval(of: .day, for: now)?.end else { throw CocoaError(.fileWriteUnknown) }
            // Fetch the bounded seven-day window; errors are not "zero data".
            let descriptor = FetchDescriptor<DailyLog>(predicate: #Predicate { $0.date >= start && $0.date < end })
            let logs = try modelContext.fetch(descriptor)
            let snapshot = WidgetSnapshotBuilder.make(logs: logs, now: now, calendar: calendar)
            guard snapshot.isValid(calendar: calendar) else { throw CocoaError(.fileWriteUnknown) }
            let bytes = try JSONEncoder().encode(snapshot)
            guard bytes.count <= OFJWidgetDataChannel.maxBytes else { throw CocoaError(.fileWriteOutOfSpace) }
            // Complete file protection: no snapshot reads while the device is
            // locked. Atomic replacement avoids partial reads. The file is a
            // regenerable cache and is excluded from device backup.
            try bytes.write(to: url, options: [.atomic, .completeFileProtection])
            var excluded = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try excluded.setResourceValues(values)
            status = .published(now)
        } catch {
            // If a new snapshot cannot be validated/published, do not retain
            // a prior snapshot falsely labeled as current.
            try? FileManager.default.removeItem(at: url)
            status = .unavailable
        }
        reload()
    }

    private func revoke() {
        guard let directory = directory() else { status = .unavailable; reload(); return }
        let url = directory.appendingPathComponent(OFJWidgetDataChannel.fileName)
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
                reload()
            }
            status = .disabled
        } catch {
            status = .unavailable
            reload()
        }
    }
}
