// OpenFoodJournal — native Home Screen widgets
// AGPL-3.0 License

import SwiftUI
import WidgetKit

private struct CalendarEntry: TimelineEntry {
    let date: Date
}

/// Dates come from the current calendar and system timeline; no app data
/// reads, writes, app group, network calls, or privacy-sensitive payloads.
private struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry {
        CalendarEntry(date: OFJWidgetCalendar.galleryDate)
    }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        completion(CalendarEntry(date: context.isPreview ? OFJWidgetCalendar.galleryDate : .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let dates = OFJWidgetCalendar.timelineDates(from: .now)
        completion(Timeline(entries: dates.map { CalendarEntry(date: $0) }, policy: .atEnd))
    }
}

private extension OFJWidgetFootprint {
    var widgetFamily: WidgetFamily {
        switch self {
        case .small: .systemSmall
        case .medium: .systemMedium
        case .large: .systemLarge
        }
    }
}

// Widget requires a no-argument initializer. Specializing the wrapper with a
// distinct design marker gives each native registration its own concrete type
// and a stable design even when WidgetKit constructs it through init().
private protocol OFJWidgetVariant {
    static var design: OFJWidgetDesign { get }
}

private enum JournalDeskVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.journalDesk }
private enum WeekPlannerVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.weekPlanner }
private enum NutritionExplorerVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.nutritionExplorer }
private enum DateCardVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.dateCard }
private enum JournalShortcutsVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.journalShortcuts }
private enum WeekStripVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.weekStrip }
private enum NutrientReviewVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.nutrientReview }
private enum ReflectionVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.reflection }
private enum MiniJournalVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.miniJournal }
private enum MiniSavedFoodsVariant: OFJWidgetVariant { static let design = OFJWidgetDesign.miniSavedFoods }

private struct OFJLauncherWidget<Variant: OFJWidgetVariant>: Widget {
    init() {}

    private var design: OFJWidgetDesign { Variant.design }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: design.kind, provider: CalendarProvider()) { entry in
            OFJWidgetPresentation(design: design, date: entry.date)
                .widgetURL(design.primaryDestination.url)
                .containerBackground(for: .widget) {
                    OFJWidgetBackground(design: design)
                }
        }
        .configurationDisplayName(Text(design.name))
        .description(Text(design.summary))
        .supportedFamilies([design.footprint.widgetFamily])
        // The shared production content owns its 14pt inset so reference art
        // and WidgetKit views use the same layout. System renders the chrome.
        .contentMarginsDisabled()
    }
}

@main
struct OFJWidgetBundle: WidgetBundle {
    @WidgetBundleBuilder
    var body: some Widget {
        #if PREVIEW
        OFJDataWidgetGroup().body
        #endif
        largeAndFirstMedium
        remainingMediumAndSmall
    }

    @WidgetBundleBuilder
    private var largeAndFirstMedium: some Widget {
        OFJLauncherWidget<JournalDeskVariant>()
        OFJLauncherWidget<WeekPlannerVariant>()
        OFJLauncherWidget<NutritionExplorerVariant>()
        OFJLauncherWidget<DateCardVariant>()
        OFJLauncherWidget<JournalShortcutsVariant>()
    }

    @WidgetBundleBuilder
    private var remainingMediumAndSmall: some Widget {
        OFJLauncherWidget<WeekStripVariant>()
        OFJLauncherWidget<NutrientReviewVariant>()
        OFJLauncherWidget<ReflectionVariant>()
        OFJLauncherWidget<MiniJournalVariant>()
        OFJLauncherWidget<MiniSavedFoodsVariant>()
    }
}
