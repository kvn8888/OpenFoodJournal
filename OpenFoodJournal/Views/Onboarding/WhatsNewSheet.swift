// OpenFoodJournal — What's New Sheet
// Shown once after updating to a new version, and again from Settings → About.
// A version picker switches between the current release and a short recap of
// the previous one. Each highlight uses a purpose-drawn template SVG from
// Assets.xcassets/WhatsNew, tinted per feature so it adapts to light and dark.
// AGPL-3.0 License

import SwiftUI
import UIKit

// MARK: - Content

/// Releases the sheet can show. The first case is the default tab.
enum WhatsNewRelease: String, CaseIterable, Identifiable, Sendable {
    case v1_6 = "1.6"
    case v1_5 = "1.5"

    static let current = Self.v1_6

    var id: String { rawValue }

    /// Two-stop gradient used for the version numeral and the page glow.
    var colors: [Color] {
        switch self {
        case .v1_6: [.teal, .indigo]
        case .v1_5: [.orange, .pink]
        }
    }
}

/// One feature highlight. A highlight with an illustration renders as a
/// featured card; the rest render as compact icon rows.
struct WhatsNewHighlight: Identifiable, Sendable {
    let id: String
    /// Template SVG asset name (28 pt grid).
    let symbol: String
    /// Optional wide template SVG for a featured card (300 × 132 grid).
    var illustration: String?
    let tint: Color
    let title: LocalizedStringResource
    let detail: LocalizedStringResource

    var isFeatured: Bool { illustration != nil }
}

/// The highlights for each release, filtered by device and by the feature
/// gates that decide whether a capability exists in this build.
enum WhatsNewContent {
    static func highlights(
        for release: WhatsNewRelease,
        environment: OFJBuildEnvironment = .current,
        isPad: Bool
    ) -> [WhatsNewHighlight] {
        switch release {
        case .v1_6: current(environment: environment, isPad: isPad)
        case .v1_5: previous
        }
    }

    private static func current(environment: OFJBuildEnvironment, isPad: Bool) -> [WhatsNewHighlight] {
        var items: [WhatsNewHighlight] = [
            WhatsNewHighlight(
                id: "background-assistant", symbol: "WhatsNewBackground", illustration: "WhatsNewArtBackground",
                tint: .teal, title: "Follow the Assistant in the background",
                detail: "Switch apps while the Assistant works. When iOS grants background time, a Live Activity shows its progress. If it pauses, reopen the chat and tap Continue."
            ),
        ]
        if isPad {
            items.append(WhatsNewHighlight(
                id: "ipad", symbol: "WhatsNewIPad", illustration: "WhatsNewArtIPad",
                tint: .indigo, title: "iPad support!",
                detail: "Turn your iPad to landscape to see meals and remaining goals side by side. In Saved Foods, tap a food to preview what one serving would add."
            ))
        }
        items.append(WhatsNewHighlight(
            id: "saved-foods", symbol: "WhatsNewSavedFoods",
            tint: .green, title: "Food Bank is now Saved Foods",
            detail: "Search by brand and food together. Try the words in either order, even in the archive."
        ))
        if AssistantScanHandoffFeature.isEnabled(in: environment) {
            items.append(WhatsNewHighlight(
                id: "scan-handoff", symbol: "WhatsNewScanAsk",
                tint: .blue, title: "Ask about a meal or label",
                detail: "Review your photos, add another angle, then send them to an Assistant draft. Add a question before you hit Send."
            ))
        }
        if AssistantComposerMotionFeature.isEnabled(in: environment) {
            items.append(WhatsNewHighlight(
                id: "composer", symbol: "WhatsNewComposer",
                tint: .cyan, title: "New controls in the composer",
                detail: "Tap + for attachments or Fast/Smart to switch modes. Each menu opens from its button. Photos move from the camera into your draft, then into the conversation when you send."
            ))
        }
        if AssistantSavedPromptsFeature.isEnabled(in: environment) {
            items.append(WhatsNewHighlight(
                id: "saved-prompts", symbol: "WhatsNewSavedPrompt",
                tint: .purple, title: "Keep a prompt you use often",
                detail: "Select text in the composer and choose Save as Prompt. Tap it to use it again, or touch and hold to rename or reorder it."
            ))
        }
        if SettingsHubFeature.isEnabled(in: environment) {
            items.append(WhatsNewHighlight(
                id: "nutrient-goals", symbol: "WhatsNewGoals",
                tint: .orange, title: "Set your own nutrient goals",
                detail: "Open Goals & Meals in Settings to set daily targets for nutrients such as sodium. In Appearance, choose the colors for your Journal and calendar rings."
            ))
        }
        items.append(WhatsNewHighlight(
            id: "siri", symbol: "WhatsNewSiri",
            tint: .pink, title: "Log a serving with Siri",
            detail: "Tell Siri the saved food and how much you ate. You can continue in the Assistant if Siri can’t find the food."
        ))
        return items
    }

    private static let previous: [WhatsNewHighlight] = [
        WhatsNewHighlight(
            id: "journal-history", symbol: "WhatsNewHistory",
            tint: .orange, title: "Journal and History",
            detail: "The Journal gained calorie-aware backgrounds and food photos. History added daily, weekly, and monthly trends with pinned nutrients."
        ),
        WhatsNewHighlight(
            id: "conversations", symbol: "WhatsNewConversations",
            tint: .indigo, title: "Nutrition conversations",
            detail: "The Assistant gained saved conversations, multiple AI providers, web research, and support for photos and PDFs."
        ),
        WhatsNewHighlight(
            id: "food-logging", symbol: "WhatsNewFoodLogging",
            tint: .green, title: "Food logging",
            detail: "Shelf suggestions, container tracking, serving conversions, and reusable calculators made it easier to log repeat meals."
        ),
    ]
}

// MARK: - Sheet

/// Presented once per version using the `lastSeenVersion` flag in ContentView,
/// and on demand from both Settings About screens.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var release = WhatsNewRelease.current
    /// Measured page width. Sheets on iPad can report a compact size class,
    /// so the column decision follows the space actually available.
    @State private var pageWidth: CGFloat = 0

    private var highlights: [WhatsNewHighlight] {
        WhatsNewContent.highlights(for: release, isPad: UIDevice.current.userInterfaceIdiom == .pad)
    }

    /// Two columns only when there is room and text is not at accessibility sizes.
    private var usesColumns: Bool {
        pageWidth >= 640 && !dynamicTypeSize.isAccessibilitySize
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    WhatsNewHeader(release: release, highlights: highlights)
                    cards
                }
                .frame(maxWidth: usesColumns ? 880 : 600, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 32)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
            // A new release starts at the top with its own content.
            .id(release)
            .transition(.opacity)
            .background { WhatsNewBackdrop(colors: release.colors) }
            .safeAreaBar(edge: .top) { versionPicker }
            .navigationTitle("What’s New")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        // On iPad a page-sized sheet leaves room for the two-column layout;
        // on iPhone it matches the standard sheet.
        .presentationSizing(.page)
    }

    private var versionPicker: some View {
        Picker("Release version", selection: $release.animation(reduceMotion ? nil : Animation.smooth(duration: 0.3))) {
            ForEach(WhatsNewRelease.allCases) { release in
                Text(verbatim: release.rawValue).tag(release)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var cards: some View {
        let featured = highlights.filter(\.isFeatured)
        let others = highlights.filter { !$0.isFeatured }
        if usesColumns {
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 16) {
                ForEach(WhatsNewRow.pairs(featured) + WhatsNewRow.pairs(others)) { row in
                    GridRow {
                        ForEach(row.items) { highlight in
                            WhatsNewCard(highlight: highlight)
                                .gridCellColumns(row.items.count == 1 ? 2 : 1)
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 12) {
                ForEach(featured + others) { WhatsNewCard(highlight: $0) }
            }
        }
    }
}

/// Up to two highlights shown side by side in the regular-width grid.
private struct WhatsNewRow: Identifiable {
    let items: [WhatsNewHighlight]
    var id: String { items.map(\.id).joined(separator: "+") }

    static func pairs(_ highlights: [WhatsNewHighlight]) -> [WhatsNewRow] {
        stride(from: 0, to: highlights.count, by: 2).map {
            WhatsNewRow(items: Array(highlights[$0 ..< min($0 + 2, highlights.count)]))
        }
    }
}

// MARK: - Header

/// Large version numeral with a fanned stack of the release's first icons.
private struct WhatsNewHeader: View {
    let release: WhatsNewRelease
    let highlights: [WhatsNewHighlight]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var numeralSize: CGFloat = 72

    private var isCurrent: Bool { release == .current }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(isCurrent ? "Latest update" : "Previous update")
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Text(verbatim: release.rawValue)
                    .font(.system(size: min(numeralSize, 132), weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LinearGradient(colors: release.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("OpenFoodJournal")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if !dynamicTypeSize.isAccessibilitySize {
                WhatsNewIconFan(highlights: Array(highlights.prefix(3)))
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(isCurrent ? "OpenFoodJournal \(release.rawValue), latest update" : "OpenFoodJournal \(release.rawValue), previous update"))
        .accessibilityAddTraits(.isHeader)
    }
}

/// Three tinted icon tiles, fanned like cards. Decorative only.
private struct WhatsNewIconFan: View {
    let highlights: [WhatsNewHighlight]
    @ScaledMetric(relativeTo: .title) private var tile: CGFloat = 52

    var body: some View {
        ZStack {
            ForEach(Array(highlights.enumerated()), id: \.element.id) { index, highlight in
                let offset = CGFloat(index) - CGFloat(highlights.count - 1) / 2
                WhatsNewIconTile(highlight: highlight, size: tile, solid: true)
                    .rotationEffect(.degrees(Double(offset) * 11))
                    .offset(x: offset * tile * 0.8, y: abs(offset) * 6)
                    .zIndex(Double(highlights.count - index))
            }
        }
        .frame(width: tile * 2.75, height: tile * 1.4)
        .accessibilityHidden(true)
    }
}

// MARK: - Cards

private struct WhatsNewCard: View {
    let highlight: WhatsNewHighlight

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .headline) private var tile: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let illustration = highlight.illustration {
                Image(illustration)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(highlight.tint)
                    .frame(maxWidth: 340, maxHeight: 132)
                    .padding(.vertical, 16)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .background(
                        highlight.tint.opacity(colorScheme == .dark ? 0.2 : 0.11),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                    )
                    .accessibilityHidden(true)
            }
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
            layout {
                if !highlight.isFeatured {
                    WhatsNewIconTile(highlight: highlight, size: tile, solid: false)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(highlight.title)
                        .font(highlight.isFeatured ? .title3.weight(.semibold) : .headline)
                        .foregroundStyle(.primary)
                    Text(highlight.detail)
                        .font(.subheadline)
                        .foregroundStyle(contrast == .increased ? HierarchicalShapeStyle.primary : HierarchicalShapeStyle.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.separator, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("whats-new.highlight.\(highlight.id)")
    }
}

/// A feature's custom SVG on a rounded tile. `solid` fills the tile with the
/// tint and draws the glyph in white (header fan); otherwise the tile is a soft
/// tint behind a colored glyph (card rows).
private struct WhatsNewIconTile: View {
    let highlight: WhatsNewHighlight
    let size: CGFloat
    let solid: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Image(highlight.symbol)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size * 0.62, height: size * 0.62)
            .foregroundStyle(solid ? AnyShapeStyle(.white) : AnyShapeStyle(highlight.tint))
            .frame(width: size, height: size)
            .background {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(solid ? AnyShapeStyle(highlight.tint.gradient) : AnyShapeStyle(highlight.tint.opacity(colorScheme == .dark ? 0.24 : 0.14)))
                    .shadow(color: solid ? .black.opacity(0.14) : .clear, radius: 6, y: 3)
            }
    }
}

/// Grouped background with a soft wash of the release colors at the top.
private struct WhatsNewBackdrop: View {
    let colors: [Color]
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let strength = colorScheme == .dark ? 0.3 : 0.2
        ZStack(alignment: .top) {
            Color(.systemGroupedBackground)
            LinearGradient(
                colors: [colors[0].opacity(strength), colors[1].opacity(strength * 0.5), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 460)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Preview

#Preview {
    WhatsNewSheet()
}
