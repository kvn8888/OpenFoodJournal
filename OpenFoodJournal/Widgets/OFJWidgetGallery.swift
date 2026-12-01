// OpenFoodJournal — Debug/Preview visual review only
// AGPL-3.0 License

#if DEBUG || PREVIEW
import SwiftUI

/// Uses the same view tree as WidgetKit using labeled synthetic fixtures. No
/// nutrition database, goals, Health, cloud data or external endpoints.
struct OFJWidgetGallery: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var selectedAppearance: ColorScheme?
    @State private var selectedFootprint: OFJWidgetFootprint = .large
    @State private var showsData = true
    @State private var layout: OFJWidgetDataLayout = .overview
    @State private var nutrient: OFJWidgetMetric = .fiber
    @State private var includeEnergy = false
    @State private var includeProtein = true
    @State private var includeCarbohydrates = true
    @State private var includeFat = true
    @State private var includeFiber = true

    private var fixtureCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 1
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Text("Preview the configurable journal widgets using labeled sample data, never your private records. Quick-launch designs remain available separately. Actual system margins and rendering may vary.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 500, alignment: .leading)
                    Picker("Widget type", selection: $showsData) {
                        Text("Journal data").tag(true)
                        Text("Quick launch").tag(false)
                    }
                    .pickerStyle(.segmented)
                    Picker("Size", selection: $selectedFootprint) {
                        Text("4×4").tag(OFJWidgetFootprint.large)
                        Text("4×2").tag(OFJWidgetFootprint.medium)
                        Text("2×2").tag(OFJWidgetFootprint.small)
                    }
                    .pickerStyle(.segmented)
                    Picker("Preview appearance", selection: $selectedAppearance) {
                        Text("System").tag(nil as ColorScheme?)
                        Text("Light").tag(ColorScheme.light as ColorScheme?)
                        Text("Dark").tag(ColorScheme.dark as ColorScheme?)
                    }
                    .pickerStyle(.segmented)
                    if showsData {
                        Picker("Content", selection: $layout) {
                            ForEach(OFJWidgetDataLayout.allCases) { item in Text(item.title).tag(item) }
                        }
                        Picker("Focused nutrient", selection: $nutrient) {
                            ForEach(OFJWidgetMetric.allCases) { item in Text(item.title).tag(item) }
                        }
                        if layout == .overview {
                            Toggle("Show energy", isOn: $includeEnergy)
                            Toggle("Show protein", isOn: $includeProtein)
                            Toggle("Show carbohydrates", isOn: $includeCarbohydrates)
                            Toggle("Show fat", isOn: $includeFat)
                            Toggle("Show fiber", isOn: $includeFiber)
                        }
                        OFJWidgetDataPresentation(
                            footprint: selectedFootprint,
                            state: .fresh(OFJWidgetDataSnapshot.artworkFixture(calendar: fixtureCalendar)),
                            selection: .init(layout: layout, nutrient: nutrient, includeEnergy: includeEnergy,
                                             includeProtein: includeProtein, includeCarbohydrates: includeCarbohydrates,
                                             includeFat: includeFat, includeFiber: includeFiber),
                            artwork: true
                        )
                        .background { OFJWidgetDataBackground() }
                        .frame(width: selectedFootprint.gallerySize.width, height: selectedFootprint.gallerySize.height)
                        .clipShape(.rect(cornerRadius: 26))
                        .environment(\.colorScheme, selectedAppearance ?? systemScheme)
                        .environment(\.calendar, fixtureCalendar)
                        .environment(\.timeZone, fixtureCalendar.timeZone)
                        .accessibilityIdentifier("widget.gallery.configurable")
                    } else {
                        ForEach(OFJWidgetDesign.allCases.filter { $0.footprint == selectedFootprint }) { design in
                            VStack(spacing: 8) {
                                Text(design.name).font(.headline)
                                OFJWidgetPresentation(design: design, date: OFJWidgetCalendar.galleryDate, linksEnabled: false)
                                    .background { OFJWidgetBackground(design: design) }
                                    .frame(width: design.footprint.gallerySize.width, height: design.footprint.gallerySize.height)
                                    .clipShape(.rect(cornerRadius: 26))
                                    .environment(\.colorScheme, selectedAppearance ?? systemScheme)
                                    .environment(\.calendar, fixtureCalendar)
                                    .environment(\.timeZone, fixtureCalendar.timeZone)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 26).strokeBorder(.secondary.opacity(0.15), lineWidth: 1)
                                    }
                                    .accessibilityElement(children: .contain)
                                    .accessibilityIdentifier("widget.gallery.\(design.id)")
                            }
                        }
                    }
                }
                .frame(maxWidth: 500)
                .padding(.horizontal, 12)
                .padding(.bottom, 20)
                .padding(.top, 8)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Widget Gallery")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
#endif
