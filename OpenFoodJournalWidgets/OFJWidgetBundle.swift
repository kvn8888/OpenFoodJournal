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

private struct OFJLauncherWidget: Widget {
    let design: OFJWidgetDesign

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
        largeAndFirstMedium
        remainingMediumAndSmall
    }

    @WidgetBundleBuilder
    private var largeAndFirstMedium: some Widget {
        OFJLauncherWidget(design: .journalDesk)
        OFJLauncherWidget(design: .weekPlanner)
        OFJLauncherWidget(design: .nutritionExplorer)
        OFJLauncherWidget(design: .dateCard)
        OFJLauncherWidget(design: .journalShortcuts)
    }

    @WidgetBundleBuilder
    private var remainingMediumAndSmall: some Widget {
        OFJLauncherWidget(design: .weekStrip)
        OFJLauncherWidget(design: .nutrientReview)
        OFJLauncherWidget(design: .reflection)
        OFJLauncherWidget(design: .miniJournal)
        OFJLauncherWidget(design: .miniSavedFoods)
    }
}
