// OpenFoodJournal — shared configurable data widget presentation
// AGPL-3.0 License

import Foundation
import SwiftUI

struct OFJWidgetDataBackground: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            scheme == .dark ? Color(red: 0.09, green: 0.12, blue: 0.15) : Color.white
            LinearGradient(colors: [Color.teal.opacity(scheme == .dark ? 0.13 : 0.10), .clear],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
        }
    }
}

/// Three widget families share real data and editable content. All nutrition
/// numbers are *recorded amounts*, not prescriptions, remaining allowances,
/// grades, targets, or judgments about adequacy.
struct OFJWidgetDataPresentation: View {
    let footprint: OFJWidgetFootprint
    let state: OFJWidgetDataState
    let selection: OFJWidgetDataSelection
    var artwork = false

    @Environment(\.colorScheme) private var scheme
    @Environment(\.calendar) private var calendar

    private var tint: Color {
        scheme == .dark ? Color(red: 0.48, green: 0.79, blue: 0.86) : Color(red: 0.10, green: 0.41, blue: 0.50)
    }
    private var tileFill: Color { tint.opacity(scheme == .dark ? 0.15 : 0.085) }
    private var small: Bool { footprint == .small }
    private var large: Bool { footprint == .large }

    var body: some View {
        Group {
            switch state {
            case .notEnabled:
                emptyState(symbol: "lock.shield", title: "Widget data is off", detail: "Enable it in Appearance settings.")
            case .unavailable:
                emptyState(symbol: "questionmark.circle", title: "Data unavailable", detail: "Open OpenFoodJournal to update.")
            case .stale:
                emptyState(symbol: "clock.arrow.circlepath", title: "Update needed", detail: "Open Journal to refresh.")
            case .fresh(let snapshot):
                if let day = snapshot.today {
                    content(snapshot, day: day)
                        .privacySensitive()
                } else {
                    emptyState(symbol: "questionmark.circle", title: "Data unavailable", detail: "Open Journal to update.")
                }
            }
        }
        .padding(small ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func emptyState(symbol: String, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: symbol).font(.title2.weight(.medium)).foregroundStyle(tint)
            Text(title).font(.headline)
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Text("Open app ↗").font(.caption2.weight(.semibold)).foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
    }

    private func content(_ snapshot: OFJWidgetDataSnapshot, day: OFJWidgetDay) -> some View {
        VStack(alignment: .leading, spacing: small ? 5 : 9) {
            HStack(spacing: 4) {
                Image(systemName: "book.pages").accessibilityHidden(true)
                Text(artwork ? "SAMPLE DATA" : "RECORDED JOURNAL")
                    .lineLimit(1).minimumScaleFactor(0.65)
                if !small {
                    Spacer(minLength: 3)
                    Text(day.date, format: .dateTime.month(.abbreviated).day())
                }
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)

            switch selection.layout {
            case .activity: activity(snapshot, day: day)
            case .overview: overview(snapshot, day: day)
            case .nutrient: nutrient(snapshot, day: day, history: false)
            case .meals: meals(snapshot, day: day)
            case .history: nutrient(snapshot, day: day, history: true)
            }

            Spacer(minLength: 0)
            HStack(spacing: 3) {
                Text("Updated")
                Text(snapshot.publishedAt, style: .time).monospacedDigit()
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .accessibilityElement(children: .combine)
        }
    }

    private func activity(_ snapshot: OFJWidgetDataSnapshot, day: OFJWidgetDay) -> some View {
        Group {
            if small {
                countHeadline(day.entryCount, label: "entries today")
                Text(day.entryCount == 0 ? "No entries recorded" : "Journal activity")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else if large {
                HStack(alignment: .top, spacing: 9) {
                    countTile(day.entryCount, label: "Entries today")
                    countTile(snapshot.days.reduce(0) { $0 + $1.entryCount }, label: "Entries over 7 days")
                }
                Text("Today's meal entries").font(.headline)
                mealRows(day, compact: false)
                Text("Entries recorded per day").font(.headline)
                entryChart(snapshot.days)
                    .frame(maxHeight: 70)
            } else {
                HStack(alignment: .center, spacing: 12) {
                    countHeadline(day.entryCount, label: "entries today")
                        .frame(maxWidth: 110, alignment: .leading)
                    Divider()
                    mealRows(day, compact: true)
                }
            }
        }
    }

    private func countHeadline(_ count: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(count, format: .number)
                .font(.system(size: small ? 41 : 35, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(tint)
                .minimumScaleFactor(0.5).lineLimit(1)
            Text(label).font(.caption.weight(.medium))
                .foregroundStyle(.secondary).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    private func countTile(_ count: Int, label: String) -> some View {
        countHeadline(count, label: label)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(tileFill, in: RoundedRectangle(cornerRadius: 12))
    }

    private func overview(_ snapshot: OFJWidgetDataSnapshot, day: OFJWidgetDay) -> some View {
        Group {
            Text("Recorded nutrients").font(small ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(1).minimumScaleFactor(0.75)
            if selection.overviewMetrics.isEmpty {
                Text("No overview nutrients selected").font(.caption).foregroundStyle(.secondary)
            } else if small {
                // A compact list keeps *every* selected metric visible, even
                // when all five values are enabled.
                VStack(spacing: 2) {
                    ForEach(selection.overviewMetrics) { metric in
                        let reading = day.reading(metric)
                        HStack(spacing: 3) {
                            Text(metric.shortTitle).foregroundStyle(.secondary)
                            Spacer(minLength: 2)
                            Text(reading.map { valueText($0.amount, unit: metric.unit) } ?? "—")
                                .fontWeight(.semibold).monospacedDigit()
                            if let reading, reading.coveredEntries < day.entryCount {
                                Text("*").foregroundStyle(.secondary)
                                    .accessibilityLabel("Partial value")
                            }
                        }
                        .font(.system(size: 10)).lineLimit(1).minimumScaleFactor(0.65)
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: large ? 2 : 3), spacing: 6) {
                    ForEach(selection.overviewMetrics) { metric in
                        metricTile(metric, reading: day.reading(metric), entries: day.entryCount, roomy: large)
                    }
                }
            }
            if large {
                Divider()
                Text("Recorded \(selection.nutrient.title.lowercased()) · 7 days")
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                nutrientChart(snapshot.days, metric: selection.nutrient)
                Text("Gaps mean no recorded value. Partial values may omit some entries.")
                    .font(.caption2).foregroundStyle(.secondary)
            } else if day.entryCount == 0 {
                Text("No entries recorded").font(.caption2).foregroundStyle(.secondary)
            } else if small && selection.overviewMetrics.contains(where: { metric in
                day.reading(metric).map { $0.coveredEntries < day.entryCount } ?? false
            }) {
                Text("* Partial value").font(.system(size: 9)).foregroundStyle(.secondary)
            }
        }
    }

    private func metricTile(_ metric: OFJWidgetMetric, reading: OFJWidgetReading?, entries: Int, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 4 : 1) {
            Text(metric.shortTitle)
                .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                .lineLimit(1)
            Text(reading.map { valueText($0.amount, unit: metric.unit) } ?? "—")
                .font(.system(roomy ? .title3 : .subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(.primary).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.65)
            if let reading, reading.coveredEntries < entries {
                Text(roomy ? "\(reading.coveredEntries)/\(entries) entries" : "Partial")
                    .font(.system(size: 9)).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .accessibilityLabel("\(reading.coveredEntries) of \(entries) entries")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(small ? 4 : 7)
        .background(tileFill, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .combine)
    }

    private func meals(_ snapshot: OFJWidgetDataSnapshot, day: OFJWidgetDay) -> some View {
        Group {
            Text("Meal entries").font(small ? .subheadline.weight(.semibold) : .headline)
            mealRows(day, compact: !large)
            if large {
                Divider()
                Text("Entries recorded per day").font(.headline)
                entryChart(snapshot.days)
                Text("These are counts of journal entries, not a measure of how much you ate.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func mealRows(_ day: OFJWidgetDay, compact: Bool) -> some View {
        VStack(spacing: compact ? 3 : 6) {
            ForEach(OFJWidgetMeal.allCases) { meal in
                HStack(spacing: 5) {
                    Image(systemName: meal.symbol).foregroundStyle(tint)
                        .frame(width: 17).accessibilityHidden(true)
                    Text(meal.title).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(day.count(meal), format: .number).fontWeight(.semibold).monospacedDigit()
                }
                .font(compact ? .caption2 : .subheadline)
                .padding(.horizontal, compact ? 3 : 10)
                .padding(.vertical, compact ? 1 : 6)
                .background(compact ? Color.clear : tileFill, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func nutrient(_ snapshot: OFJWidgetDataSnapshot, day: OFJWidgetDay, history: Bool) -> some View {
        let metric = selection.nutrient
        let reading = day.reading(metric)
        return Group {
            Text(history ? "\(metric.title) · 7 days" : "\(metric.title) recorded")
                .font(small ? .subheadline.weight(.semibold) : .headline)
                .lineLimit(2).minimumScaleFactor(0.75)
            if small && history {
                nutrientChart(snapshot.days, metric: metric)
                    .frame(maxHeight: 53)
            } else if !small && !large {
                HStack(spacing: 10) {
                    nutrientHeadline(metric, reading: reading, entries: day.entryCount)
                        .frame(maxWidth: 125, alignment: .leading)
                    Divider()
                    if history {
                        nutrientChart(snapshot.days, metric: metric)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Today's coverage").font(.caption.weight(.semibold))
                            Text("\(reading?.coveredEntries ?? 0) of \(day.entryCount) entries")
                                .font(.subheadline.weight(.semibold)).monospacedDigit()
                            Text(reading == nil ? "No recorded value" :
                                 ((reading?.coveredEntries ?? 0) < day.entryCount ? "Some entries omit this nutrient" : "Recorded in every entry"))
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                nutrientHeadline(metric, reading: reading, entries: day.entryCount)
                if large {
                    Divider()
                    Text("Recorded amounts by day").font(.headline)
                    nutrientChart(snapshot.days, metric: metric)
                    Text("Missing values are not counted as zero. Partial readings may omit entries.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func nutrientHeadline(_ metric: OFJWidgetMetric, reading: OFJWidgetReading?, entries: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(reading.map { valueText($0.amount, unit: metric.unit) } ?? "—")
                .font(.system(size: large ? 42 : (small ? 28 : 26), weight: .semibold, design: .rounded))
                .foregroundStyle(tint).monospacedDigit()
                .minimumScaleFactor(0.45).lineLimit(1)
            Text(reading.map { "Today · \($0.coveredEntries)/\(entries) entries" } ?? "No recorded value today")
                .font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }

    private func entryChart(_ days: [OFJWidgetDay]) -> some View {
        chart(days, values: days.map { Double($0.entryCount) }, partial: days.map { _ in false }, unit: "entries")
    }

    private func nutrientChart(_ days: [OFJWidgetDay], metric: OFJWidgetMetric) -> some View {
        chart(days, values: days.map { $0.reading(metric)?.amount },
              partial: days.map { day in day.reading(metric).map { $0.coveredEntries < day.entryCount } ?? false },
              unit: metric.unit)
    }

    private func chart(_ days: [OFJWidgetDay], values: [Double?], partial: [Bool], unit: String) -> some View {
        let maximum = max(values.compactMap { $0 }.max() ?? 0, 1)
        return GeometryReader { proxy in
            let height = max(6, proxy.size.height - 19)
            HStack(alignment: .bottom, spacing: small ? 4 : 7) {
                ForEach(days.indices, id: \.self) { index in
                    let day = days[index]
                    let value = values[index]
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if let value {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(tint.opacity(partial[index] ? 0.40 : 0.78))
                                .frame(height: max(value == 0 ? 2 : 4, height * CGFloat(value / maximum)))
                        } else {
                            Capsule().fill(.secondary.opacity(0.45)).frame(height: 2)
                        }
                        Text(day.date, format: .dateTime.day())
                            .font(.system(size: 9)).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(day.date.formatted(.dateTime.month().day())), \(value.map { valueText($0, unit: unit) } ?? "not recorded")\(partial[index] ? ", partial coverage" : "")")
                }
            }
        }
        .frame(minHeight: small ? 36 : 52)
    }

    private func valueText(_ amount: Double, unit: String) -> String {
        amount.formatted(.number.precision(.fractionLength(0...1))) + " " + unit
    }
}

/// Ten labeled synthetic artifact combinations (3 large/5 medium/2 small).
/// Live widgets remain configurable beyond these example layouts.
nonisolated enum OFJWidgetDataArtworkCase: String, CaseIterable, Identifiable, Sendable {
    case activityLarge, overviewLarge, nutrientLarge
    case activityMedium, overviewMedium, nutrientMedium, mealsMedium, historyMedium
    case activitySmall, nutrientSmall
    var id: String { rawValue }
    var footprint: OFJWidgetFootprint {
        switch self {
        case .activityLarge, .overviewLarge, .nutrientLarge: .large
        case .activityMedium, .overviewMedium, .nutrientMedium, .mealsMedium, .historyMedium: .medium
        case .activitySmall, .nutrientSmall: .small
        }
    }
    var selection: OFJWidgetDataSelection {
        switch self {
        case .activityLarge, .activityMedium, .activitySmall: .init(layout: .activity)
        case .overviewLarge, .overviewMedium: .init(layout: .overview, nutrient: .fiber, includeEnergy: true)
        case .nutrientLarge, .nutrientMedium, .nutrientSmall: .init(layout: .nutrient, nutrient: .fiber)
        case .mealsMedium: .init(layout: .meals)
        case .historyMedium: .init(layout: .history, nutrient: .iron)
        }
    }
}
