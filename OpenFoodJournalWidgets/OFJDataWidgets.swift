// OpenFoodJournal — Edit Widget configuration and protected snapshot reader
// AGPL-3.0 License

import SwiftUI
import WidgetKit
import AppIntents

extension OFJWidgetDataLayout: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Content" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [
            .activity: "Journal activity", .overview: "Recorded nutrients",
            .nutrient: "Focused nutrient", .meals: "Meal entries", .history: "Seven-day history"
        ]
    }
}

extension OFJWidgetMetric: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Nutrient" }
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] {
        [
            .energy: "Energy", .protein: "Protein", .carbohydrates: "Carbohydrates", .fat: "Fat",
            .fiber: "Fiber", .sodium: "Sodium", .calcium: "Calcium", .iron: "Iron",
            .potassium: "Potassium", .magnesium: "Magnesium", .vitaminC: "Vitamin C"
        ]
    }
}

struct OFJJournalWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Journal data"
    static var description = IntentDescription("Choose the recorded journal information that appears on this widget.")

    @Parameter(title: "Content", default: .activity)
    var layout: OFJWidgetDataLayout

    @Parameter(title: "Focused nutrient", default: .protein)
    var nutrient: OFJWidgetMetric

    @Parameter(title: "Show energy in nutrient overview", default: false)
    var includeEnergy: Bool

    var selection: OFJWidgetDataSelection {
        .init(layout: layout, nutrient: nutrient, includeEnergy: includeEnergy)
    }
}

private struct OFJDataEntry: TimelineEntry {
    let date: Date
    let state: OFJWidgetDataState
    let selection: OFJWidgetDataSelection
}

private struct OFJDataProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OFJDataEntry {
        .init(date: .now, state: .notEnabled, selection: .init())
    }

    func snapshot(for configuration: OFJJournalWidgetIntent, in context: Context) async -> OFJDataEntry {
        let now = Date.now
        // The system's gallery must never expose actual personal journal data.
        let state: OFJWidgetDataState = context.isPreview ? .notEnabled :
            .read(directory: OFJWidgetDataChannel.directory(), now: now)
        return .init(date: now, state: state, selection: configuration.selection)
    }

    func timeline(for configuration: OFJJournalWidgetIntent, in context: Context) async -> Timeline<OFJDataEntry> {
        let now = Date.now
        let state = OFJWidgetDataState.read(directory: OFJWidgetDataChannel.directory(), now: now)
        let first = OFJDataEntry(date: now, state: state, selection: configuration.selection)
        if case .fresh(let snapshot) = state {
            let expiry = snapshot.expiry()
            // Schedule an actual stale placeholder, not a stale copy of the
            // values labeled today if WidgetKit delays the requested reload.
            let stale = OFJDataEntry(date: expiry, state: .stale, selection: configuration.selection)
            return Timeline(entries: [first, stale], policy: .atEnd)
        }
        return Timeline(entries: [first], policy: .after(now.addingTimeInterval(30 * 60)))
    }
}

private protocol OFJDataFamily {
    static var footprint: OFJWidgetFootprint { get }
    static var family: WidgetFamily { get }
    static var title: String { get }
}

private enum SmallJournalData: OFJDataFamily {
    static let footprint = OFJWidgetFootprint.small
    static let family = WidgetFamily.systemSmall
    static let title = "Journal Snapshot"
}
private enum MediumJournalData: OFJDataFamily {
    static let footprint = OFJWidgetFootprint.medium
    static let family = WidgetFamily.systemMedium
    static let title = "Journal Overview"
}
private enum LargeJournalData: OFJDataFamily {
    static let footprint = OFJWidgetFootprint.large
    static let family = WidgetFamily.systemLarge
    static let title = "Journal Dashboard"
}

private struct OFJDataWidget<Family: OFJDataFamily>: Widget {
    init() {}

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ofj.data.\(Family.footprint.rawValue)", intent: OFJJournalWidgetIntent.self, provider: OFJDataProvider()) { entry in
            OFJWidgetDataPresentation(footprint: Family.footprint, state: entry.state, selection: entry.selection)
                .widgetURL(OFJWidgetDestination.journal.url)
                .containerBackground(for: .widget) { OFJWidgetDataBackground() }
        }
        .configurationDisplayName(Text(Family.title))
        .description("Choose journal activity, recorded nutrients, meal entry counts, or a selected nutrient's history. Enable sharing in Appearance first.")
        .supportedFamilies([Family.family])
        .contentMarginsDisabled()
    }
}

struct OFJDataWidgetGroup: WidgetBundle {
    @WidgetBundleBuilder var body: some Widget {
        OFJDataWidget<LargeJournalData>()
        OFJDataWidget<MediumJournalData>()
        OFJDataWidget<SmallJournalData>()
    }
}
