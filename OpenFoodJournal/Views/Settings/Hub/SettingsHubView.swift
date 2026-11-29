// OpenFoodJournal — Modular Hub Settings: root
// AGPL-3.0 License
//
// Root order follows the approved prototype: collapsing large title and live
// search, then Environment (Preview/Debug only), Daily targets, AI & models
// readiness, and one category module, with a quiet footer.

import SwiftUI
import SwiftData

/// Entry point pushed from the Journal toolbar in Preview and Debug builds.
struct SettingsHubView: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var costAccumulators: [GeminiCostAccumulator]

    @AppStorage(OFJAccentTheme.storageKey) private var accentThemeRawValue = OFJAccentTheme.defaultTheme.rawValue
    @AppStorage(AIProviderSettings.assistantProviderKey) private var assistantProviderRawValue = ""
    @AppStorage(AIProviderSettings.assistantResearchProviderKey) private var researchProviderRawValue = AssistantResearchProvider.modelProvider.rawValue
    // `UserGoals` stores these keys with observation ignored, so the hub
    // reads them directly to stay live after edits.
    @AppStorage(SettingsHubGoalKeys.calories) private var dailyCalories = SettingsHubGoalKeys.defaultCalories
    @AppStorage(SettingsHubGoalKeys.protein) private var dailyProtein = SettingsHubGoalKeys.defaultProtein
    @AppStorage(SettingsHubGoalKeys.carbs) private var dailyCarbs = SettingsHubGoalKeys.defaultCarbs
    @AppStorage(SettingsHubGoalKeys.fat) private var dailyFat = SettingsHubGoalKeys.defaultFat

    @State private var credentials = SettingsHubCredentialStatus()
    @State private var query = ""
    /// iPad Design B: the page open beside the index in a wide window.
    @State private var split = SettingsHubSplitSelection(route: .goalsMeals)

    private var environment: OFJBuildEnvironment { .current }

    var body: some View {
        OFJPaneLayoutReader { layout, _ in
            // Two columns only when the form keeps readable label widths;
            // portrait and narrow windows keep the grouped index and push.
            if layout == .wide {
                HStack(spacing: 0) {
                    index
                        .frame(width: OFJSelectionMetrics.settingsIndexWidth)
                        .environment(\.settingsHubSplitSelection, split)
                    Rectangle()
                        .fill(SettingsHubColor.hairline)
                        .frame(width: 1)
                        .ignoresSafeArea()
                    SettingsHubDestination(route: split.route)
                        .id(split.route)
                        .environment(\.settingsHubEmbeddedPage, true)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("settings.split.detail")
                }
            } else {
                index
            }
        }
        .navigationDestination(for: SettingsHubRoute.self) { route in
            // Destinations are hosted by the Journal's NavigationStack, not
            // inside this view, so they need the credential state injected.
            SettingsHubDestination(route: route)
                .environment(credentials)
        }
        .environment(credentials)
        .onAppear {
            if assistantProviderRawValue.isEmpty {
                assistantProviderRawValue = AssistantProvider.stored().rawValue
            }
            credentials.refresh()
            _ = GeminiCostAccumulator.current(in: modelContext)
            try? modelContext.save()
        }
    }

    private var index: some View {
        SettingsHubPage(title: "Settings", largeTitle: true) {
            SettingsHubSearchField(text: $query)
            if trimmedQuery.isEmpty {
                rootModules
            } else {
                SettingsHubSearchResults(query: trimmedQuery, environment: environment)
            }
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewBuilder
    private var rootModules: some View {
        if environment != .release {
            SettingsHubModule {
                SettingsHubNavigationRow(
                    icon: .buildEnvironment,
                    title: environment.displayName,
                    subtitle: "Separate from the App Store app",
                    route: .environment,
                    identifier: "settings.hub.environment"
                ) {
                    if let badge = environment.shortBadge {
                        SettingsHubEnvironmentBadge(text: badge, isDebug: environment == .debug)
                    }
                }
            }
        }

        SettingsHubDailyTargetsModule(
            calories: dailyCalories,
            breakdown: SettingsHubMacroBreakdown(
                protein: dailyProtein,
                carbs: dailyCarbs,
                fat: dailyFat
            )
        )

        SettingsHubAIReadinessModule(
            lines: readinessLines
        )

        SettingsHubModule {
            SettingsHubNavigationRow(icon: .appearance, title: "Appearance", route: .appearance, identifier: "settings.hub.appearance") {
                HStack(spacing: 6) {
                    Circle()
                        .fill(accentTheme.accentColor)
                        .frame(width: 12, height: 12)
                        .accessibilityHidden(true)
                    SettingsHubValue(accentTheme.displayName)
                }
            }
            SettingsHubNavigationRow(icon: .goals, title: "Goals & meals", route: .goalsMeals, identifier: "settings.hub.goals")
            SettingsHubNavigationRow(icon: .foodBank, title: "Saved Foods", route: .foodBank, identifier: "settings.hub.food-bank")
            SettingsHubNavigationRow(
                icon: .usage,
                title: "Usage & cost",
                value: "\(SettingsHubFormat.cost(totalCost)) est.",
                route: .usage,
                identifier: "settings.hub.usage"
            )
            SettingsHubNavigationRow(icon: .health, title: "Health & connections", route: .connections, identifier: "settings.hub.connections")
            SettingsHubNavigationRow(icon: .data, title: "Data & backup", route: .data, identifier: "settings.hub.data")
            SettingsHubNavigationRow(icon: .privacy, title: "Privacy & safety", route: .safety, identifier: "settings.hub.safety")
            SettingsHubNavigationRow(icon: .about, title: "About", route: .about, identifier: "settings.hub.about")
        }

        Text("OpenFoodJournal \(SettingsHubAppInfo.version)")
            .font(.caption)
            .multilineTextAlignment(.center)
            .lineSpacing(3)
            .foregroundStyle(SettingsHubColor.tertiaryText)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }

    private var accentTheme: OFJAccentTheme { OFJAccentTheme.resolved(from: accentThemeRawValue) }

    private var totalCost: Double {
        costAccumulators.reduce(0) { $0 + $1.totalEstimatedTokenCostUSD }
    }

    private var readinessLines: [SettingsHubAIReadinessModule.Line] {
        let assistant = AssistantProvider(rawValue: assistantProviderRawValue) ?? AssistantProvider.stored()
        let research = AssistantResearchProvider(rawValue: researchProviderRawValue) ?? .modelProvider
        let saved = credentials.saved
        return [
            .init(
                title: "Assistant",
                value: assistant.displayName,
                readiness: .init(credential: .init(assistant: assistant), saved: saved)
            ),
            .init(
                title: "Research",
                value: research == .modelProvider ? "Model’s built-in search" : research.displayName,
                readiness: .init(credential: .init(research: research), saved: saved)
            ),
        ]
    }
}

enum SettingsHubAppInfo {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}

// MARK: - Search

private struct SettingsHubSearchField: View {
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            SettingsHubIconView(.search, scale: 18 / 22)
                .foregroundStyle(SettingsHubColor.secondaryText)
            TextField("Search settings", text: $text, prompt: Text("Search settings").foregroundStyle(SettingsHubColor.secondaryText))
                .font(.body)
                .focused($focused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityAddTraits(.isSearchField)
                .accessibilityIdentifier("settings.hub.search")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(SettingsHubColor.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 12)
        .frame(minHeight: 44)
        .background(SettingsHubColor.fill, in: .rect(cornerRadius: SettingsHubMetrics.fieldRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SettingsHubMetrics.fieldRadius, style: .continuous)
                .strokeBorder(.tint, lineWidth: focused ? 2 : 0)
        }
    }
}

private struct SettingsHubSearchResults: View {
    let query: String
    let environment: OFJBuildEnvironment

    var body: some View {
        let results = SettingsHubSearchIndex.results(for: query, in: environment)
        if results.isEmpty {
            Text("No settings match “\(query)”.")
                .font(.subheadline)
                .foregroundStyle(SettingsHubColor.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .padding(.horizontal, 20)
        } else {
            SettingsHubModule("\(results.count) result\(results.count == 1 ? "" : "s")") {
                ForEach(results) { entry in
                    SettingsHubNavigationRow(icon: entry.icon, title: entry.title, subtitle: entry.crumb, route: entry.route)
                }
            }
        }
    }
}

// MARK: - Environment

struct SettingsHubEnvironmentBadge: View {
    let text: String
    let isDebug: Bool

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(0.88)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .foregroundStyle(isDebug ? AnyShapeStyle(.tint) : AnyShapeStyle(SettingsHubColor.warning))
            .background(
                isDebug ? AnyShapeStyle(TintShapeStyle().opacity(0.15)) : AnyShapeStyle(SettingsHubColor.warning.opacity(0.15)),
                in: .rect(cornerRadius: 8, style: .continuous)
            )
    }
}

// MARK: - Daily targets

struct SettingsHubDailyTargetsModule: View {
    let calories: Double
    let breakdown: SettingsHubMacroBreakdown

    @ScaledMetric(relativeTo: .title) private var calorieSize: CGFloat = 26

    var body: some View {
        SettingsHubModule {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Daily targets")
                            .font(.subheadline.weight(.semibold))
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(Int(calories.rounded()).formatted())
                                .font(.system(size: calorieSize, weight: .bold, design: .rounded))
                                .tracking(-0.5)
                                .monospacedDigit()
                                .ofjNumericTextTransition(value: calories)
                            Text("kcal")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SettingsHubColor.secondaryText)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Daily targets, \(Int(calories.rounded()).formatted()) kilocalories")
                    Spacer(minLength: 0)
                    SettingsHubRouteLink(route: .goalsMeals) {
                        Text("Adjust")
                    }
                    .buttonStyle(SettingsHubPillButtonStyle(kind: .primary))
                    .accessibilityHint("Opens Goals & meals")
                    .accessibilityIdentifier("settings.hub.adjust-goals")
                }
                SettingsHubMacroBar(breakdown: breakdown)
                    .padding(.top, 19)
            }
            .padding(.top, 18)
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
    }
}

/// Gram and macro labels above a 5 pt segmented bar with real goal-dependent
/// widths (share of macro-derived calories).
struct SettingsHubMacroBar: View {
    let breakdown: SettingsHubMacroBreakdown

    var body: some View {
        VStack(spacing: 6) {
            SettingsHubWeightedRowLayout(weights: breakdown.labelWeights, spacing: 2) {
                ForEach(breakdown.macros) { macro in
                    VStack(spacing: 2) {
                        Text("\(Int(macro.grams.rounded()).formatted()) g")
                            .font(.system(.callout, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        HStack(spacing: 4) {
                            if breakdown.usesLegend {
                                Circle()
                                    .fill(macro.color)
                                    .frame(width: 6, height: 6)
                            }
                            Text(macro.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(SettingsHubColor.secondaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            SettingsHubWeightedRowLayout(
                weights: breakdown.segments.map(\.calories),
                spacing: SettingsHubMetrics.macroSegmentGap
            ) {
                ForEach(breakdown.segments) { macro in
                    Rectangle().fill(macro.color)
                }
            }
            .frame(height: SettingsHubMetrics.macroTrackHeight)
            .frame(maxWidth: .infinity)
            .background(SettingsHubColor.fill)
            .clipShape(Capsule())
            .accessibilityHidden(true)
        }
        .animation(.smooth(duration: 0.35), value: breakdown)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Daily macronutrient targets")
        .accessibilityValue(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        breakdown.macros.map { macro in
            let percent = Int((breakdown.share(of: macro.kind) * 100).rounded())
            return "\(macro.name) \(Int(macro.grams.rounded())) grams, \(percent) percent of macro calories"
        }
        .joined(separator: ", ")
    }
}

// MARK: - AI readiness

struct SettingsHubAIReadinessModule: View {
    struct Line: Identifiable, Equatable {
        var title: String
        var value: String
        var readiness: SettingsHubReadiness
        var id: String { title }
    }

    let lines: [Line]
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 78

    var body: some View {
        SettingsHubModule {
            SettingsHubRouteLink(route: .ai) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        SettingsHubRowLabel(icon: .assistant, title: "AI & models")
                        SettingsHubChevron()
                    }
                    .settingsHubRowFrame()
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(lines) { line in
                            HStack(spacing: 10) {
                                Text(line.title)
                                    .foregroundStyle(SettingsHubColor.secondaryText)
                                    .frame(width: labelWidth, alignment: .leading)
                                Text(line.value)
                                    .foregroundStyle(SettingsHubColor.primaryText)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                SettingsHubChip(readiness: line.readiness, compact: true)
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.leading, SettingsHubMetrics.iconSeparatorInset)
                    .padding(.trailing, SettingsHubMetrics.rowHorizontalPadding)
                    .padding(.top, -6)
                    .padding(.bottom, 16)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(SettingsHubRowButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("AI and models")
            .accessibilityValue(lines.map { "\($0.title): \($0.value), \($0.readiness.title)" }.joined(separator: ". "))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("settings.hub.ai")
        }
    }
}
