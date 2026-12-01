// OpenFoodJournal — shared Home Screen widget presentation
// AGPL-3.0 License

import Foundation
import SwiftUI

/// Every widget link selects a root tab only. There is no write, prompt, record
/// ID, or arbitrary URL payload. Different installed builds use different
/// schemes; they never claim each other's links.
nonisolated enum OFJWidgetDestination: String, CaseIterable, Hashable, Sendable {
    case journal, savedFoods = "saved-foods", history, assistant

    static var scheme: String {
        #if DEBUG
        "ofj-dev-widget"
        #elseif PREVIEW
        "ofj-preview-widget"
        #else
        "ofj-widget"
        #endif
    }

    var url: URL {
        URL(string: "\(Self.scheme)://open/\(rawValue)")!
    }

    static func parse(_ url: URL, scheme: String = Self.scheme) -> Self? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme == scheme, components.host == "open",
              components.user == nil, components.password == nil, components.port == nil,
              components.query == nil, components.fragment == nil else { return nil }
        // The exact encoded path must match a known destination. Do not accept
        // encoded aliases, arbitrary paths, or extra segments.
        return allCases.first { components.percentEncodedPath == "/\($0.rawValue)" }
    }

    var title: String {
        switch self {
        case .journal: "Journal"
        case .savedFoods: "Saved Foods"
        case .history: "History"
        case .assistant: "Assistant"
        }
    }

    var symbol: String {
        switch self {
        case .journal: "book.pages"
        case .savedFoods: "refrigerator"
        case .history: "chart.xyaxis.line"
        case .assistant: "sparkles"
        }
    }
}

nonisolated enum OFJWidgetFootprint: String, CaseIterable, Sendable {
    case small, medium, large

    /// Reference iPhone gallery dimensions only. Actual widget size is set by
    /// WidgetKit for the host device and the SwiftUI layout adapts to it.
    var gallerySize: CGSize {
        switch self {
        case .small: CGSize(width: 158, height: 158)
        case .medium: CGSize(width: 338, height: 158)
        case .large: CGSize(width: 338, height: 354)
        }
    }
}

/// Stable identifiers for ten individually addable widgets. A single catalog
/// drives the shipping extension, Debug/Preview gallery, and contract tests.
nonisolated enum OFJWidgetDesign: String, CaseIterable, Identifiable, Sendable {
    case journalDesk, weekPlanner, nutritionExplorer
    case dateCard, journalShortcuts, weekStrip, nutrientReview, reflection
    case miniJournal, miniSavedFoods

    var id: String { rawValue }
    var kind: String { "ofj.\(rawValue)" }

    var footprint: OFJWidgetFootprint {
        switch self {
        case .journalDesk, .weekPlanner, .nutritionExplorer: .large
        case .dateCard, .journalShortcuts, .weekStrip, .nutrientReview, .reflection: .medium
        case .miniJournal, .miniSavedFoods: .small
        }
    }

    var name: String {
        switch self {
        case .journalDesk: "Journal Desk"
        case .weekPlanner: "Week Calendar"
        case .nutritionExplorer: "Nutrition Explorer"
        case .dateCard: "Today's Journal"
        case .journalShortcuts: "Journal Shortcuts"
        case .weekStrip: "Week at a Glance"
        case .nutrientReview: "Nutrition Review"
        case .reflection: "Reflect & Ask"
        case .miniJournal: "Journal Date"
        case .miniSavedFoods: "Saved Foods"
        }
    }

    var summary: String {
        switch self {
        case .journalDesk: "Today's date and shortcuts to your four main app tabs."
        case .weekPlanner: "The local calendar week, with links to Journal and History."
        case .nutritionExplorer: "Find energy and nutrient details in History."
        case .dateCard: "A date card that opens your Journal."
        case .journalShortcuts: "Jump into the Journal or your reusable food collection."
        case .weekStrip: "Your calendar week and a shortcut to History."
        case .nutrientReview: "Open nutrition history to explore your recorded nutrients."
        case .reflection: "Open History for review or Assistant for a conversation."
        case .miniJournal: "Open the Journal from a compact calendar card."
        case .miniSavedFoods: "Open your reusable food collection."
        }
    }

    var primaryDestination: OFJWidgetDestination {
        switch self {
        case .journalDesk, .weekPlanner, .dateCard, .journalShortcuts, .miniJournal: .journal
        case .nutritionExplorer, .weekStrip, .nutrientReview, .reflection: .history
        case .miniSavedFoods: .savedFoods
        }
    }
}

/// Quick-launch calendar fixtures have no journal, Health, goal or saved-food data.
/// The separate opt-in Preview snapshot powers configurable data widgets.
nonisolated enum OFJWidgetCalendar {
    static func week(containing date: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start
            ?? calendar.startOfDay(for: date)
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func timelineDates(from now: Date, calendar: Calendar = .autoupdatingCurrent) -> [Date] {
        let start = calendar.startOfDay(for: now)
        return [now] + (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }
}

/// This fixed, non-health fixture makes gallery captures reproducible.
extension OFJWidgetCalendar {
    static let galleryDate = Date(timeIntervalSince1970: 1_796_212_800) // 2026-12-02, UTC midday
}

private extension OFJWidgetDesign {
    func accent(in scheme: ColorScheme) -> Color {
        let rgb: (Double, Double, Double) = switch self {
        case .journalDesk, .dateCard, .miniJournal: (0.14, 0.48, 0.57)
        case .weekPlanner, .weekStrip: (0.29, 0.39, 0.71)
        case .nutritionExplorer, .nutrientReview: (0.60, 0.35, 0.18)
        case .journalShortcuts, .miniSavedFoods: (0.55, 0.33, 0.61)
        case .reflection: (0.34, 0.42, 0.66)
        }
        let lift = scheme == .dark ? 0.46 : 0.0
        return Color(red: rgb.0 + (1 - rgb.0) * lift,
                     green: rgb.1 + (1 - rgb.1) * lift,
                     blue: rgb.2 + (1 - rgb.2) * lift)
    }
}

struct OFJWidgetBackground: View {
    let design: OFJWidgetDesign
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            scheme == .dark ? Color(red: 0.10, green: 0.10, blue: 0.12) : Color.white
            LinearGradient(
                colors: [design.accent(in: scheme).opacity(scheme == .dark ? 0.17 : 0.13), .clear],
                startPoint: .topTrailing, endPoint: .bottomLeading
            )
        }
    }
}

/// Shared content is used verbatim by the extension and in-app gallery. The
/// gallery disables links. Small native widgets route as a single widgetURL;
/// medium/large widgets support distinct Link targets.
struct OFJWidgetPresentation: View {
    let design: OFJWidgetDesign
    let date: Date
    var linksEnabled = true

    @Environment(\.colorScheme) private var scheme
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    private var accent: Color { design.accent(in: scheme) }
    private var cardFill: Color { scheme == .dark ? .white.opacity(0.10) : design.accent(in: scheme).opacity(0.075) }

    var body: some View {
        Group {
            switch design {
            case .journalDesk: journalDesk
            case .weekPlanner: weekPlanner
            case .nutritionExplorer: nutritionExplorer
            case .dateCard: dateCard
            case .journalShortcuts: journalShortcuts
            case .weekStrip: weekStrip
            case .nutrientReview: nutrientReview
            case .reflection: reflection
            case .miniJournal: miniJournal
            case .miniSavedFoods: miniSavedFoods
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func eyebrow(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(accent)
            .lineLimit(1)
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.system(.title2, design: .rounded, weight: .bold))
            .lineLimit(2)
            .minimumScaleFactor(0.75)
    }

    private func format(_ value: Date, _ format: Date.FormatStyle) -> String {
        var style = format
        style.calendar = calendar
        style.locale = locale
        style.timeZone = calendar.timeZone
        return style.format(value)
    }

    private func dayNumber(size: CGFloat) -> some View {
        Text(format(date, .dateTime.day()))
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(accent)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func dateLine() -> some View {
        Text(format(date, .dateTime.weekday(.wide).month(.abbreviated)))
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }

    private func calendarStrip() -> some View {
        HStack(spacing: 4) {
            ForEach(OFJWidgetCalendar.week(containing: date, calendar: calendar), id: \.self) { day in
                let selected = calendar.isDate(day, inSameDayAs: date)
                VStack(spacing: 4) {
                    Text(format(day, .dateTime.weekday(.narrow)))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(format(day, .dateTime.day()))
                        .font(.system(.subheadline, design: .rounded, weight: selected ? .bold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(selected ? accent : Color.primary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(selected ? cardFill : .clear, in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 9).strokeBorder(accent.opacity(0.65), lineWidth: 1)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(format(day, .dateTime.weekday(.wide).month().day()))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private func linked<Content: View>(_ destination: OFJWidgetDestination, @ViewBuilder content: () -> Content) -> some View {
        if linksEnabled && design.footprint != .small {
            Link(destination: destination.url, label: content).buttonStyle(.plain)
                .accessibilityLabel("Open \(destination.title)")
        } else {
            content()
        }
    }

    private func tile(_ destination: OFJWidgetDestination, detail: String? = nil) -> some View {
        linked(destination) {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: destination.symbol)
                    .font(.system(.title2, weight: .medium))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(destination.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                if let detail {
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(10)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 14))
        }
    }

    private func action(_ destination: OFJWidgetDestination, title: String) -> some View {
        linked(destination) {
            HStack(spacing: 5) {
                Text(title).font(.caption.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(accent)
            .frame(maxWidth: .infinity)
            .padding(10)
            .background(cardFill, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var journalDesk: some View {
        VStack(alignment: .leading, spacing: 11) {
            eyebrow("OPENFOODJOURNAL", symbol: "book.pages")
            HStack(alignment: .bottom, spacing: 12) {
                dayNumber(size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    heading("Your journal")
                    dateLine()
                }
                .padding(.bottom, 4)
                Spacer(minLength: 0)
            }
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    tile(.journal, detail: "Record & review")
                    tile(.savedFoods, detail: "Reusable foods")
                }
                HStack(spacing: 8) {
                    tile(.history, detail: "Past days")
                    tile(.assistant, detail: "Open a conversation")
                }
            }
        }
    }

    private var weekPlanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            eyebrow("CALENDAR", symbol: "calendar")
            heading("This week")
            Text(format(date, .dateTime.month(.wide).year()))
                .font(.subheadline).foregroundStyle(.secondary)
            calendarStrip()
                .padding(.vertical, 8)
            Divider()
            Text("Review a day or browse your previous entries in the app.")
                .font(.subheadline).foregroundStyle(.secondary)
                .lineLimit(3)
            Spacer(minLength: 1)
            HStack(spacing: 8) {
                tile(.journal)
                tile(.history)
            }
            .frame(maxHeight: 90)
        }
    }

    private var nutritionExplorer: some View {
        VStack(alignment: .leading, spacing: 10) {
            eyebrow("NUTRITION", symbol: "chart.xyaxis.line")
            heading("Explore your nutrition")
            Text("See your recorded nutrients in History.")
                .font(.caption).foregroundStyle(.secondary)
            nutrientRow("Energy", detail: "Energy in your recorded foods", symbol: "bolt")
            nutrientRow("Macronutrients", detail: "Protein, carbohydrates and fat", symbol: "chart.pie")
            nutrientRow("Vitamins & minerals", detail: "Details by nutrient", symbol: "leaf")
            Spacer(minLength: 0)
            action(.history, title: "Review in History")
        }
    }

    private func nutrientRow(_ title: String, detail: String, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title3.weight(.medium))
                .foregroundStyle(accent)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }

    private var dateCard: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                eyebrow(format(date, .dateTime.month(.wide).year()), symbol: "calendar")
                dayNumber(size: 58)
                Text(format(date, .dateTime.weekday(.wide)))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider()
            VStack(alignment: .leading, spacing: 7) {
                heading("Your journal")
                Spacer(minLength: 0)
                action(.journal, title: "Open Journal")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var journalShortcuts: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("QUICK ACCESS", symbol: "square.grid.2x2")
            HStack(spacing: 8) {
                tile(.journal, detail: "Record & review")
                tile(.savedFoods, detail: "Reusable foods")
            }
        }
    }

    private var weekStrip: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                eyebrow("THIS WEEK", symbol: "calendar")
                Spacer(minLength: 0)
                Text(format(date, .dateTime.month(.abbreviated).year()))
                    .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            }
            calendarStrip()
            Spacer(minLength: 0)
            action(.history, title: "Open History")
        }
    }

    private var nutrientReview: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("NUTRITION REVIEW", symbol: "chart.pie")
            HStack(spacing: 7) {
                nutrientChip("Energy", symbol: "bolt")
                nutrientChip("Macros", symbol: "chart.pie")
                nutrientChip("Micros", symbol: "leaf")
            }
            Spacer(minLength: 0)
            action(.history, title: "Explore recorded nutrients")
        }
    }

    private func nutrientChip(_ title: String, symbol: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(accent).accessibilityHidden(true)
            Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(cardFill, in: RoundedRectangle(cornerRadius: 10))
    }

    private var reflection: some View {
        VStack(alignment: .leading, spacing: 8) {
            eyebrow("REFLECT & ASK", symbol: "sparkles")
            HStack(spacing: 8) {
                tile(.history, detail: "Browse previous days")
                tile(.assistant, detail: "Start a conversation")
            }
        }
    }

    private var miniJournal: some View {
        VStack(alignment: .leading, spacing: 5) {
            eyebrow(format(date, .dateTime.weekday(.abbreviated).month(.abbreviated)), symbol: "calendar")
            dayNumber(size: 50)
            Spacer(minLength: 0)
            HStack {
                Text("Journal").font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right").font(.caption2.weight(.semibold)).foregroundStyle(accent)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var miniSavedFoods: some View {
        VStack(alignment: .leading, spacing: 5) {
            eyebrow("COLLECTION", symbol: "bookmark")
            Image(systemName: "refrigerator")
                .font(.system(size: 39, weight: .light))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Spacer(minLength: 0)
            Text("Saved Foods")
                .font(.system(.headline, design: .rounded, weight: .semibold))
                .minimumScaleFactor(0.75)
            Text("Open collection").font(.caption2).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
