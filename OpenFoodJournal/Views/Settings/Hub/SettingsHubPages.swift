// OpenFoodJournal — Modular Hub Settings: category destinations
// AGPL-3.0 License
//
// Hub pages one level below the root. Each page owns the real settings it
// shows (AppStorage keys, services, SwiftData) and reuses the shipped native
// editors where they already exist: Journal Background, Shelf
// Recommendations, Turso Integration and Sources & Disclaimers.

import SwiftUI
import SwiftData

struct SettingsHubDestination: View {
    let route: SettingsHubRoute

    var body: some View {
        switch route {
        case .environment: SettingsHubEnvironmentPage()
        case .experiments: SettingsHubExperimentsPage()
        case .appearance: SettingsHubAppearancePage()
        case .journalBackground: JournalBackgroundPresetsPage()
        case .goalsMeals: SettingsHubGoalsMealsPage()
        case .micronutrientGoals: MicronutrientGoalsPage()
        case .ai: SettingsHubAIPage()
        case .assistant: SettingsHubAssistantPage()
        case .research: SettingsHubResearchPage()
        case .keys: SettingsHubKeysPage()
        case .key(let credential): SettingsHubKeyPage(credential: credential)
        case .usage: SettingsHubUsagePage()
        case .foodBank: SettingsHubFoodBankPage()
        case .shelf: SettingsHubShelfDestination()
        case .foodIcons: SettingsHubFoodIconsPage()
        case .connections: SettingsHubConnectionsPage()
        case .appleHealth: SettingsHubAppleHealthPage()
        case .turso: TursoIntegrationSettingsView()
        case .data: SettingsHubDataPage()
        case .safety: SettingsHubSafetyPage()
        case .disclaimers: HealthDisclaimerView()
        case .about: SettingsHubAboutPage()
        case .assistantInstructions: SettingsHubAssistantInstructionsPage()
        case .savedPrompts: AssistantSavedPromptsManager()
        }
    }
}

#if PREVIEW
private struct PreviewSampleJournalModule: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(\.modelContext) private var context
    @State private var available = false
    @State private var message: String?

    var body: some View {
        SettingsHubModule("Sample data", footer: message ?? "Adds seven days of sample meals and four saved foods to this Preview app.") {
            SettingsHubActionRow(icon: .journal, title: "Add sample journal", identifier: "settings.preview.seed") {
                do {
                    let added = try PreviewSampleJournal.addIfEmpty(to: context)
                    available = false
                    message = added ? "Sample meals are ready in Journal, History, and \(foodCollectionName.title)." : "This Preview app already contains data."
                } catch {
                    message = "Couldn’t add the sample journal. Try again."
                }
            }
            .disabled(!available)
        }
        .onAppear {
            do {
                available = try PreviewSampleJournal.isEmpty(context)
                message = available ? nil : "This Preview app already contains data."
            } catch {
                available = false
                message = "Couldn’t check the journal. Reopen this page to try again."
            }
        }
    }
}
#endif

// MARK: - Build Environment

/// Designs under trial in Preview and Debug. Choices stay on this device and
/// Release ignores them.
struct SettingsHubExperimentsPage: View {
    @AppStorage(JournalCalendarStyle.storageKey) private var storedStyle = JournalCalendarStyle.classic.rawValue
    @AppStorage(JournalPadDesign.storageKey) private var storedDesign = JournalPadDesign.current.rawValue
    @AppStorage(JournalTableArrangement.storageKey) private var storedArrangement = JournalTableArrangement.byMeal.rawValue

    var body: some View {
        SettingsHubPage(title: "Experiments") {
            // Both choices are stored on this device, so they only appear where they work.
            if UIDevice.current.userInterfaceIdiom == .pad {
                let design = JournalPadDesign.resolved(stored: storedDesign)
                SettingsHubModule(
                    "iPad Journal",
                    footer: "Changes Journal on this iPad. Narrow windows keep the iPhone design.",
                    iconRows: false
                ) {
                    ForEach(JournalPadDesign.allCases) { option in
                        choice(
                            option.title, detail: option.detail, selected: design == option,
                            identifier: "settings.experiments.journal.\(option.rawValue)"
                        ) { storedDesign = option.rawValue }
                    }
                }
                if design == .table {
                    let arrangement = JournalTableArrangement.resolved(stored: storedArrangement)
                    SettingsHubModule("Table layout", iconRows: false) {
                        ForEach(JournalTableArrangement.allCases) { option in
                            choice(
                                option.title, detail: option.detail, selected: arrangement == option,
                                identifier: "settings.experiments.table.\(option.rawValue)"
                            ) { storedArrangement = option.rawValue }
                        }
                    }
                }
            }
            SettingsHubModule(
                "Journal calendar",
                footer: "Changes the week strip at the top of Journal on this device. Classic is the App Store design.",
                iconRows: false
            ) {
                ForEach(JournalCalendarStyle.allCases) { style in
                    choice(
                        style.title, selected: JournalCalendarStyle.resolved(stored: storedStyle) == style,
                        identifier: "settings.experiments.calendar.\(style.rawValue)",
                        action: { storedStyle = style.rawValue }
                    ) {
                        JournalCalendarStyleSample(style: style)
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                            .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private func choice(
        _ title: String, detail: String? = nil, selected: Bool, identifier: String,
        action: @escaping () -> Void, @ViewBuilder sample: () -> some View = { EmptyView() }
    ) -> some View {
        Button(action: action) {
            HStack(spacing: SettingsHubMetrics.rowSpacing) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(SettingsHubColor.primaryText)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(SettingsHubColor.secondaryText)
                    }
                }
                .multilineTextAlignment(.leading)
                .padding(.vertical, detail == nil ? 0 : 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                sample()
                SettingsHubIconView(.check, scale: 20 / 22)
                    .foregroundStyle(.tint)
                    .opacity(selected ? 1 : 0)
            }
            .settingsHubRowFrame()
        }
        .buttonStyle(SettingsHubRowButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier(identifier)
    }
}

struct SettingsHubEnvironmentPage: View {
    private let environment = OFJBuildEnvironment.current

    var body: some View {
        SettingsHubPage(title: "Build Environment") {
            SettingsHubModule(
                footer: "This app has its own bundle ID and private iCloud container.",
                iconRows: false
            ) {
                SettingsHubValueRow(icon: .buildEnvironment, title: "Environment") {
                    Text(environment.displayName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(environment == .preview ? SettingsHubColor.warning : SettingsHubColor.secondaryText)
                }
                identifierField("Bundle ID", Bundle.main.bundleIdentifier ?? environment.expectedBundleIdentifier)
                identifierField("iCloud container", MacrosApp.cloudKitContainerIdentifier)
            }
            #if PREVIEW
            PreviewICloudEventModule()
            PreviewSampleJournalModule()
            #endif
            if environment == .preview {
                SettingsHubModule("In this build") {
                    SettingsHubNoteRow(icon: .health, text: "Apple Health is off by default and asks for confirmation before writing.")
                    SettingsHubNoteRow(icon: .cloud, text: "Turso mirroring is allowed for testing — use a dedicated preview database only.")
                    SettingsHubNoteRow(icon: .about, text: "Onboarding skips the Apple Health step.")
                }
            } else if environment == .debug {
                SettingsHubModule("In this build") {
                    SettingsHubNoteRow(icon: .health, text: "Apple Health is unavailable in developer builds.")
                    SettingsHubNoteRow(icon: .cloud, text: "Turso mirroring is disabled in developer builds.")
                }
            }
        }
    }

    private func identifierField(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(SettingsHubColor.secondaryText)
            Text(value)
                .font(.system(.subheadline, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, OFJSpace.s14)
                .padding(.vertical, 11)
                .frame(minHeight: 44)
                .background(SettingsHubColor.fill, in: .rect(cornerRadius: SettingsHubMetrics.fieldRadius))
        }
        .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 14)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Appearance

struct SettingsHubAppearancePage: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Environment(\.journalPalette) private var palette
    @AppStorage(OFJAccentTheme.storageKey) private var accentThemeRawValue = OFJAccentTheme.defaultTheme.rawValue
    @AppStorage(LogFoodArtworkLayout.manualResizeKey) private var manualArtworkResize = false
    @AppStorage(FoodCollectionName.usePantryKey) private var usePantry = FoodCollectionName.defaultUsePantry
    @AppStorage(JournalAppearanceSettings.showFoodImagesKey) private var showFoodImages = JournalAppearanceSettings.defaultShowFoodImages

    var body: some View {
        SettingsHubPage(title: "Appearance") {
            SettingsHubModule(
                "Accent color",
                footer: "Harvest Orange also gives Log Food a warm background."
            ) {
                ForEach(OFJAccentTheme.allCases) { theme in
                    let selected = OFJAccentTheme.resolved(from: accentThemeRawValue) == theme
                    Button {
                        accentThemeRawValue = theme.rawValue
                    } label: {
                        HStack(spacing: SettingsHubMetrics.rowSpacing) {
                            Circle()
                                .fill(theme.accentColor)
                                .overlay { Circle().strokeBorder(.black.opacity(0.08), lineWidth: 1) }
                                .frame(width: 22, height: 22)
                            Text(theme.displayName)
                                .font(.body)
                                .foregroundStyle(SettingsHubColor.primaryText)
                                .padding(.vertical, SettingsHubMetrics.rowVerticalPadding)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if selected {
                                SettingsHubIconView(.check, scale: 20 / 22)
                                    .foregroundStyle(.tint)
                            }
                        }
                        .settingsHubRowFrame()
                    }
                    .buttonStyle(SettingsHubRowButtonStyle())
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(selected ? [.isSelected] : [])
                    .accessibilityIdentifier("settings.hub.accent.\(theme.rawValue)")
                }
            }

            SettingsHubModule("Log Food", footer: "Log Food opens expanded. Turn this on to switch sizes by tapping the image or name.") {
                SettingsHubToggleRow(icon: .image, title: "Tap to resize food artwork", isOn: $manualArtworkResize, identifier: "settings.hub.artwork-resize")
            }

            SettingsHubModule("Collection name", footer: "Changes the collection name on this device. Your saved foods stay the same.") {
                SettingsHubToggleRow(icon: .foodBank, title: "Use Pantry instead of Saved Foods", isOn: $usePantry, identifier: "settings.hub.use-pantry")
            }

            SettingsHubModule(
                "Journal",
                footer: "Shows images from \(foodCollectionName.title) beside journal entries without generating images or making AI requests."
            ) {
                SettingsHubNavigationRow(
                    icon: .journal,
                    title: "Background gradient",
                    subtitle: paletteSummary,
                    route: .journalBackground,
                    identifier: "settings.hub.journal-background"
                ) {
                    SettingsHubPaletteChip(palette: palette)
                }
                .accessibilityHint("Choose an appearance preset or customize gradient colors")
                SettingsHubToggleRow(icon: .image, title: "Show food images", isOn: $showFoodImages, identifier: "settings.hub.show-food-images")
                    .onChange(of: showFoodImages) { tursoMirror.scheduleMirror(reason: "journal-image-appearance") }
            }
        }
    }

    private var paletteSummary: String {
        JournalGradientPreset.displayName(for: palette)
    }
}

/// Four inner-color bands, one per calorie state.
private struct SettingsHubPaletteChip: View {
    let palette: JournalPalette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(OFJColor.JournalCalorieState.allCases, id: \.self) { state in
                Rectangle().fill(palette.strength == 0 ? SettingsHubColor.fill : palette.color(.inner, for: state))
            }
        }
        .frame(width: 34, height: 20)
        .clipShape(.rect(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(SettingsHubColor.hairline, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Goals & Meals

struct SettingsHubGoalsMealsPage: View {
    @Environment(MealTimeSettings.self) private var mealTimeSettings
    // Same keys as `UserGoals`, read here so edits re-render immediately.
    @AppStorage(SettingsHubGoalKeys.calories) private var dailyCalories = SettingsHubGoalKeys.defaultCalories
    @AppStorage(SettingsHubGoalKeys.protein) private var dailyProtein = SettingsHubGoalKeys.defaultProtein
    @AppStorage(SettingsHubGoalKeys.carbs) private var dailyCarbs = SettingsHubGoalKeys.defaultCarbs
    @AppStorage(SettingsHubGoalKeys.fat) private var dailyFat = SettingsHubGoalKeys.defaultFat

    var body: some View {
        SettingsHubPage(title: "Goals & Meals") {
            SettingsHubModule("Daily targets", iconRows: false) {
                SettingsHubGoalField(title: "Calories", unit: "kcal", value: $dailyCalories)
                SettingsHubGoalField(title: "Protein", unit: "g", value: $dailyProtein)
                SettingsHubGoalField(title: "Carbs", unit: "g", value: $dailyCarbs)
                SettingsHubGoalField(title: "Fat", unit: "g", value: $dailyFat)
            }

            SettingsHubModule(footer: atwaterFooter, iconRows: false) {
                SettingsHubValueRow(title: "Macro-derived calories") {
                    Text("\(Int(macroCalories.rounded()).formatted()) kcal")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(SettingsHubColor.secondaryText)
                        .ofjNumericTextTransition(value: macroCalories)
                }
            }

            SettingsHubModule {
                SettingsHubNavigationRow(icon: .goals, title: "Micronutrient goals", route: .micronutrientGoals)
            }

            SettingsHubModule("Start times", iconRows: false) {
                mealStart("Breakfast starts", \.breakfastStartMinutes)
                mealStart("Lunch starts", \.lunchStartMinutes)
                mealStart("Dinner starts", \.dinnerStartMinutes)
            }

            SettingsHubModule("Meal windows", iconRows: false) {
                SettingsHubValueRow(title: "Breakfast", value: mealTimeSettings.rangeText(for: .breakfast))
                SettingsHubValueRow(title: "Lunch", value: mealTimeSettings.rangeText(for: .lunch))
                SettingsHubValueRow(title: "Dinner", value: mealTimeSettings.rangeText(for: .dinner))
            }

            SettingsHubModule(
                footer: "Entries are grouped into Breakfast, Lunch, or Dinner by the time you tap Add. Dinner carries through the night until Breakfast begins, while Snack is set manually."
            ) {
                SettingsHubActionRow(icon: .reset, title: "Restore default meal times") {
                    mealTimeSettings.resetToDefaults()
                }
                .disabled(mealTimeSettings.isDefaultSchedule)
            }
        }
    }

    private var macroCalories: Double {
        dailyProtein * 4 + dailyCarbs * 4 + dailyFat * 9
    }

    /// Kevin's approved copy, with the "Atwater system" source link.
    private var atwaterFooter: Text {
        var link = AttributedString("Atwater system")
        link.link = URL(string: "https://en.wikipedia.org/wiki/Atwater_system")
        link.underlineStyle = .single
        return Text("Estimates use standard Atwater factors (4 kcal/g for protein and carbs, 9 kcal/g for fat). ")
            + Text(link)
    }

    private func mealStart(_ title: String, _ keyPath: ReferenceWritableKeyPath<MealTimeSettings, Int>) -> some View {
        HStack {
            Text(title)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            DatePicker(
                title,
                selection: Binding(
                    get: { mealTimeSettings.date(forMinuteOfDay: mealTimeSettings[keyPath: keyPath]) },
                    set: { mealTimeSettings[keyPath: keyPath] = mealTimeSettings.minuteOfDay(from: $0) }
                ),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
        }
        .settingsHubRowFrame()
    }
}

/// Inline numeric target. Valid input is saved immediately; the field
/// reformats to a whole number when editing ends.
private struct SettingsHubGoalField: View {
    let title: String
    let unit: String
    @Binding var value: Double

    @State private var text = ""
    @State private var isFocused = false

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
            OFJNumericTextField(placeholder: "0", text: $text, isFocused: $isFocused, textAlignment: .right)
                .frame(width: 84 - 28)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .ofjFieldSurface(cornerRadius: SettingsHubMetrics.fieldRadius)
                .accessibilityLabel(title)
                .accessibilityValue("\(text) \(unit)")
            Text(unit)
                .font(.subheadline)
                .foregroundStyle(SettingsHubColor.secondaryText)
                .frame(width: 30, alignment: .leading)
                .accessibilityHidden(true)
        }
        .settingsHubRowFrame()
        .onAppear { text = Self.format(value) }
        .onChange(of: text) { _, newValue in
            if let parsed = OFJNumericInput.parse(newValue), parsed >= 0 { value = parsed }
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { text = Self.format(value) }
        }
        .onChange(of: value) { _, newValue in
            if !isFocused { text = Self.format(newValue) }
        }
    }

    private static func format(_ value: Double) -> String {
        String(format: "%.0f", value)
    }
}

// MARK: - Food Bank

struct SettingsHubFoodBankPage: View {
    @Environment(\.foodCollectionName) private var foodCollectionName
    @Environment(ScanService.self) private var scanService
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Query private var preferences: [Preferences]
    @Query private var savedFoods: [SavedFood]
    @AppStorage(FoodBankEmojiSettings.autoGenerateKey) private var autoGenerateFoodIcons = FoodBankEmojiSettings.defaultEnabled
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useGeneratedImages = FoodBankEmojiSettings.defaultEnabled

    var body: some View {
        SettingsHubPage(title: foodCollectionName.title) {
            SettingsHubModule("Suggestions") {
                SettingsHubNavigationRow(
                    icon: .foodBank,
                    title: "Shelf recommendations",
                    subtitle: "Good Fits at the top of \(foodCollectionName.title)",
                    value: (preferences.first?.shelfRecommendationsEnabled ?? true) ? "On" : "Off",
                    route: .shelf,
                    identifier: "settings.hub.shelf"
                )
            }
            SettingsHubModule(
                "Food icons",
                footer: "Newly saved foods get icons automatically when generation is on. You can generate missing icons for older foods."
            ) {
                SettingsHubToggleRow(icon: .assistant, title: "Generate food icons", isOn: $autoGenerateFoodIcons, identifier: "settings.food-icons.generate")
                    .onChange(of: autoGenerateFoodIcons) {
                        tursoMirror.scheduleMirror(reason: "food_emoji_setting_changed")
                        if autoGenerateFoodIcons && useGeneratedImages {
                            scanService.resumeQueuedFoodIconImageGeneration()
                        }
                    }
                SettingsHubNavigationRow(
                    icon: .image,
                    title: "Icon settings",
                    value: "\(missingCount.formatted()) missing",
                    route: .foodIcons,
                    identifier: "settings.hub.food-icons"
                )
            }
        }
    }

    private var missingCount: Int {
        useGeneratedImages
            ? savedFoods.filter(\.needsFoodBankGeneratedIconImage).count
            : savedFoods.filter(\.needsFoodBankEmoji).count
    }
}

/// Opens the shipped Shelf editor, creating the Preferences row if needed.
struct SettingsHubShelfDestination: View {
    @Environment(\.modelContext) private var modelContext
    @Query private var preferences: [Preferences]

    var body: some View {
        if let preferences = preferences.first {
            ShelfRecommendationSettingsView(preferences: preferences)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(SettingsHubColor.canvas.ignoresSafeArea())
                .onAppear {
                    _ = Preferences.current(in: modelContext)
                    try? modelContext.save()
                }
        }
    }
}

struct SettingsHubFoodIconsPage: View {
    @Environment(ScanService.self) private var scanService
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Environment(SettingsHubCredentialStatus.self) private var credentials
    @Query private var savedFoods: [SavedFood]
    @AppStorage(FoodBankEmojiSettings.autoGenerateKey) private var autoGenerateFoodIcons = FoodBankEmojiSettings.defaultEnabled
    @AppStorage(FoodBankEmojiSettings.useGeneratedIconImagesKey) private var useGeneratedImages = FoodBankEmojiSettings.defaultEnabled
    @AppStorage(AIProviderSettings.foodIconImageProviderKey) private var imageProviderRawValue = FoodIconImageProvider.automaticSelection
    @AppStorage(AIProviderSettings.assistantProviderKey) private var assistantProviderRawValue = ""
    @AppStorage(AIProviderSettings.openAICompatibleBaseURLKey) private var compatibleBaseURL = AIProviderSettings.defaultOpenAICompatibleBaseURL
    @AppStorage(AIProviderSettings.openAIImageModelKey) private var openAIImageModel = AIProviderSettings.defaultOpenAIImageModel
    @AppStorage(AIProviderSettings.openAICompatibleImageModelKey) private var compatibleImageModel = AIProviderSettings.defaultOpenAICompatibleImageModel

    var body: some View {
        SettingsHubPage(title: "Food Icons") {
            SettingsHubModule(footer: "New foods get images when a supported API key is available. Automatic follows your configured provider; generate missing icons below for older foods.") {
                SettingsHubToggleRow(icon: .assistant, title: "Generate food icons", isOn: $autoGenerateFoodIcons, identifier: "settings.food-icons.generate")
                    .onChange(of: autoGenerateFoodIcons) {
                        tursoMirror.scheduleMirror(reason: "food_emoji_setting_changed")
                        resumeIfNeeded()
                    }
                SettingsHubToggleRow(icon: .image, title: "Use generated food images", isOn: $useGeneratedImages, identifier: "settings.food-icons.images")
                    .onChange(of: useGeneratedImages) {
                        tursoMirror.scheduleMirror(reason: "food_icon_mode_changed")
                        resumeIfNeeded()
                    }
                if useGeneratedImages {
                    SettingsHubPickerRow(icon: .settings, title: "Image provider", selection: $imageProviderRawValue, identifier: "settings.food-icons.provider") {
                        Text("Automatic").tag(FoodIconImageProvider.automaticSelection)
                        ForEach(FoodIconImageProvider.allCases) { provider in
                            Text(provider.displayName).tag(provider.rawValue)
                        }
                    }
                    .onChange(of: imageProviderRawValue) {
                        if autoGenerateFoodIcons { scanService.resumeQueuedFoodIconImageGeneration() }
                    }
                }
            }

            if useGeneratedImages && imageProvider == .openAI {
                SettingsHubModule("OpenAI images", iconRows: false) {
                    SettingsHubKeyStatusRow(credential: .openAI)
                    SettingsHubFieldRow(title: "Image model", text: $openAIImageModel, placeholder: AIProviderSettings.defaultOpenAIImageModel)
                }
            }
            if useGeneratedImages && imageProvider == .gemini {
                SettingsHubModule("Gemini images", iconRows: false) {
                    SettingsHubKeyStatusRow(credential: .gemini)
                    SettingsHubValueRow(icon: .image, title: "Image model", value: "Nano Banana 2 Lite")
                }
            }
            if useGeneratedImages && imageProvider == .openAICompatible {
                SettingsHubModule("Image endpoint", iconRows: false) {
                    SettingsHubKeyStatusRow(credential: .openAICompatible)
                    SettingsHubFieldRow(title: "Base URL", text: $compatibleBaseURL, placeholder: "https://api.meta.ai/v1", keyboard: .URL)
                    SettingsHubFieldRow(title: "Image model", text: $compatibleImageModel)
                }
            }

            SettingsHubModule("Library", footer: libraryFooter) {
                SettingsHubValueRow(icon: .foodBank, title: useGeneratedImages ? "Missing images" : "Missing emojis", value: missingCount.formatted())
                SettingsHubValueRow(icon: .data, title: "Image storage", value: storageText)
                if scanService.isAssigningFoodEmojis {
                    SettingsHubStack {
                        ProgressView(
                            value: Double(scanService.foodEmojiCompletedCount),
                            total: Double(max(scanService.foodEmojiTotalCount, 1))
                        )
                        Text(progressText)
                            .font(.footnote)
                            .foregroundStyle(SettingsHubColor.secondaryText)
                    }
                } else if !scanService.foodEmojiProgressMessage.isEmpty {
                    SettingsHubNoteRow(text: scanService.foodEmojiProgressMessage)
                }
                SettingsHubActionRow(
                    icon: useGeneratedImages ? SettingsHubIcon.image : SettingsHubIcon.assistant,
                    title: useGeneratedImages ? "Generate missing images" : "Generate missing emojis"
                ) {
                    Task {
                        if useGeneratedImages {
                            await scanService.backfillMissingFoodIconImages()
                        } else {
                            await scanService.backfillMissingFoodEmojis()
                        }
                    }
                }
                .disabled(!autoGenerateFoodIcons || !hasRequiredKey || scanService.isAssigningFoodEmojis || missingCount == 0)
                if autoGenerateFoodIcons && !hasRequiredKey {
                    SettingsHubNoteRow(icon: .key, text: "Add your AI provider’s API key in Settings.", warning: true)
                }
            }
        }
    }

    private var imageProvider: FoodIconImageProvider {
        FoodIconImageProvider.resolve(selection: imageProviderRawValue,
                                      assistant: AssistantProvider(rawValue: assistantProviderRawValue) ?? AssistantProvider.stored()) {
            credentials.isSaved(.init(iconImage: $0))
        }
    }

    private var requiredCredential: SettingsHubCredential {
        useGeneratedImages
            ? .init(iconImage: imageProvider)
            : .init(assistant: AssistantProvider(rawValue: assistantProviderRawValue) ?? AssistantProvider.stored())
    }

    private var hasRequiredKey: Bool { credentials.isSaved(requiredCredential) }

    private var libraryFooter: String {
        guard useGeneratedImages else { return "Food emojis use your Assistant provider (\(requiredCredential.displayName))." }
        switch imageProvider {
        case .openAI:
            return "OpenAI receives the food name and brand and bills your API account for image generation."
        case .gemini:
            return "Nano Banana 2 Lite generates icons using your Gemini API key."
        case .openAICompatible:
            return "Your image provider must support /images/generations. Icons are saved at 160 px."
        }
    }

    private var missingCount: Int {
        useGeneratedImages
            ? savedFoods.filter(\.needsFoodBankGeneratedIconImage).count
            : savedFoods.filter(\.needsFoodBankEmoji).count
    }

    private var storageText: String {
        let foods = savedFoods.filter(\.hasGeneratedFoodIconImage)
        guard !foods.isEmpty else { return "0 images" }
        let bytes = foods.reduce(0) { $0 + ($1.generatedIconImageData?.count ?? 0) }
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        return "\(foods.count.formatted()) image\(foods.count == 1 ? "" : "s") · \(size)"
    }

    private var progressText: String {
        let message = scanService.foodEmojiProgressMessage
        guard scanService.foodEmojiTotalCount > 0 else { return message }
        return "\(message) (\(scanService.foodEmojiCompletedCount.formatted())/\(scanService.foodEmojiTotalCount.formatted()))"
    }

    private func resumeIfNeeded() {
        if autoGenerateFoodIcons && useGeneratedImages {
            scanService.resumeQueuedFoodIconImageGeneration()
        }
    }
}

// MARK: - Usage & Cost

struct SettingsHubUsagePage: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TursoMirrorService.self) private var tursoMirror
    @Query private var accumulators: [GeminiCostAccumulator]
    @State private var confirmReset = false

    var body: some View {
        SettingsHubPage(title: "Usage & Cost") {
            SettingsHubModule {
                SettingsHubValueRow(icon: .usage, title: "Estimated token cost") {
                    Text(SettingsHubFormat.cost(total(\.totalEstimatedTokenCostUSD)))
                        .font(.system(.callout, design: .rounded, weight: .bold))
                        .monospacedDigit()
                        .ofjNumericTextTransition(value: total(\.totalEstimatedTokenCostUSD))
                }
                SettingsHubValueRow(
                    icon: .diagnostics,
                    title: "Requests",
                    subtitle: "\(count(\.successfulRequests).formatted()) succeeded · \(count(\.failedRequests).formatted()) failed",
                    value: count(\.totalRequests).formatted()
                )
                SettingsHubValueRow(icon: .data, title: "Tokens", subtitle: cachedSubtitle, value: "\(SettingsHubFormat.compact(count(\.totalInputTokens))) in · \(SettingsHubFormat.compact(count(\.totalOutputTokens))) out")
                if count(\.totalThinkingTokens) > 0 {
                    SettingsHubValueRow(icon: .assistant, title: "Thinking tokens", value: count(\.totalThinkingTokens).formatted())
                }
                if count(\.groundedSearchPrompts) > 0 {
                    SettingsHubValueRow(icon: .research, title: "Legacy grounded searches", value: "\(count(\.groundedSearchPrompts).formatted()) prompts")
                }
                if count(\.totalRequests) > 0 {
                    SettingsHubValueRow(icon: .mealSchedule, title: "Last estimate", value: lastEstimate)
                }
            }
            SettingsHubModule(footer: "Gemini and Azure OpenAI costs are estimates based on published rates. Your price may differ. Images use reported token counts when available. Unpriced models show usage only. Resetting these totals does not affect your bill.") {
                SettingsHubActionRow(icon: .reset, title: "Reset usage total", tone: .danger) {
                    confirmReset = true
                }
                .disabled(count(\.totalRequests) == 0)
            }
        }
        .confirmationDialog("Reset AI Usage Total?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Total", role: .destructive, action: reset)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the local estimated cost and token counters. It does not affect provider billing history.")
        }
    }

    private func total(_ keyPath: KeyPath<GeminiCostAccumulator, Double>) -> Double {
        accumulators.reduce(0) { $0 + $1[keyPath: keyPath] }
    }

    private func count(_ keyPath: KeyPath<GeminiCostAccumulator, Int>) -> Int {
        accumulators.reduce(0) { $0 + $1[keyPath: keyPath] }
    }

    private var cachedSubtitle: String? {
        let cached = count(\.totalCachedInputTokens)
        return cached > 0 ? "\(SettingsHubFormat.compact(cached)) cached input" : nil
    }

    private var lastEstimate: String {
        guard let last = accumulators
            .compactMap({ accumulator in accumulator.lastRecordedAt.map { (accumulator, $0) } })
            .max(by: { $0.1 < $1.1 })?.0
        else { return "None yet" }
        let date = last.lastRecordedAt.map { $0.formatted(.relative(presentation: .named)) } ?? ""
        let cost = last.lastEstimatedTokenCostUSD
        let costText = cost > 0 && cost < 0.01 ? String(format: "$%.4f", locale: Locale(identifier: "en_US_POSIX"), cost) : SettingsHubFormat.cost(cost)
        return [costText, last.lastModel ?? "Unknown model", date].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func reset() {
        if accumulators.isEmpty {
            GeminiCostAccumulator.current(in: modelContext).reset()
        } else {
            for accumulator in accumulators { accumulator.reset() }
        }
        let daily = (try? modelContext.fetch(FetchDescriptor<ChatUsageDailyAggregate>())) ?? []
        for aggregate in daily { modelContext.delete(aggregate) }
        try? modelContext.save()
        tursoMirror.scheduleMirror(reason: "gemini_cost_reset")
    }
}

// MARK: - Health & Connections

/// Apple Health write toggle with the Preview opt-in guard.
struct SettingsHubAppleHealthToggle: View {
    @Environment(HealthKitService.self) private var healthKit
    @AppStorage("healthkit.enabled") private var healthKitEnabled = false
    @State private var confirmPreviewOptIn = false

    var body: some View {
        SettingsHubToggleRow(
            icon: .health,
            title: "Write to Apple Health",
            isOn: Binding(get: { healthKitEnabled }, set: { wantsEnabled in
                if wantsEnabled && OFJBuildEnvironment.current.requiresHealthKitOptInWarning {
                    confirmPreviewOptIn = true
                } else {
                    healthKitEnabled = wantsEnabled
                    if wantsEnabled { Task { await healthKit.requestAuthorization() } }
                }
            }),
            identifier: "settings.hub.apple-health"
        )
        .confirmationDialog("Enable Apple Health in Preview?", isPresented: $confirmPreviewOptIn, titleVisibility: .visible) {
            Button("Enable for Debugging", role: .destructive) {
                healthKitEnabled = true
                Task { await healthKit.requestAuthorization() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Apple Health is shared across all apps on this iPhone. Enabling this in OFJ Preview will write test meals into your real Apple Health data alongside OpenFoodJournal.\n\nOnly enable this when investigating a HealthKit issue. You can remove Preview samples afterward in Health → Sharing → Apps → OFJ Preview → Delete All Data.")
        }
    }
}

/// Notes that follow the Apple Health toggle.
struct SettingsHubAppleHealthNotes: View {
    @Environment(HealthKitService.self) private var healthKit
    @AppStorage("healthkit.enabled") private var healthKitEnabled = false

    var body: some View {
        if OFJBuildEnvironment.current.requiresHealthKitOptInWarning && !healthKitEnabled {
            SettingsHubNoteRow(icon: .privacy, text: "Apple Health is off by default in Preview to keep test meals out of your Health history.")
        }
        if healthKitEnabled && !healthKit.isAuthorized {
            SettingsHubNoteRow(icon: .info, text: "Allow OFJ to write nutrition data in Apple Health.", warning: true)
        }
    }
}

struct SettingsHubConnectionsPage: View {
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(TursoMirrorService.self) private var tursoMirror
    @AppStorage("off.contributeEnabled") private var offContributeEnabled = false
    @AppStorage("off.contributionSuccessCount") private var offContributionSuccessCount = 0
    @AppStorage("off.lastContributionAt") private var offLastContributionAt: Double = 0

    var body: some View {
        SettingsHubPage(title: "Health & Connections") {
            SettingsHubModule("Apple Health", footer: "Apple Health does not support added sugars or trans fat, so those stay in OpenFoodJournal only.") {
                SettingsHubAppleHealthToggle()
                SettingsHubAppleHealthNotes()
                SettingsHubNavigationRow(
                    icon: .reset,
                    title: "Sync & repair",
                    value: "\(nutritionStore.entriesNeedingHealthSync().count.formatted()) pending",
                    route: .appleHealth,
                    identifier: "settings.hub.health-sync"
                )
            }
            #if !PREVIEW || OFF_LABEL_UPLOAD
            SettingsHubModule("Open Food Facts", footer: "After a barcode scan, choose a package label photo to share. Only confirmed uploads count.") {
                SettingsHubToggleRow(icon: .integrations, title: "Offer to share label photos", isOn: $offContributeEnabled)
                SettingsHubValueRow(icon: .privacy, title: "Contribution status", subtitle: contributionStatus) {
                    EmptyView()
                }
            }
            #endif
            SettingsHubModule("Mirror") {
                SettingsHubNavigationRow(icon: .cloud, title: "Turso", value: tursoStatus, route: .turso, identifier: "settings.hub.turso")
            }
        }
    }

    private var tursoStatus: String {
        if OFJBuildEnvironment.current == .debug { return "Unavailable" }
        if tursoMirror.isEnabled { return "On" }
        return KeychainService.hasTursoCredentials ? "Off" : "Not set up"
    }

    private var contributionStatus: String {
        guard offContributionSuccessCount > 0 else {
            return "No confirmed uploads yet."
        }
        let countText = offContributionSuccessCount == 1 ? "1 successful upload" : "\(offContributionSuccessCount) successful uploads"
        guard offLastContributionAt > 0 else { return "\(countText) recorded." }
        let date = Date(timeIntervalSince1970: offLastContributionAt)
        return "\(countText). Last confirmed \(date.formatted(date: .abbreviated, time: .shortened))."
    }
}

struct SettingsHubAppleHealthPage: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(HealthKitService.self) private var healthKit
    @AppStorage("healthkit.enabled") private var healthKitEnabled = false
    @State private var isSyncing = false
    @State private var confirmRepair = false
    @State private var resultMessage: String?

    var body: some View {
        SettingsHubPage(title: "Apple Health") {
            SettingsHubModule {
                SettingsHubAppleHealthToggle()
                SettingsHubAppleHealthNotes()
                SettingsHubValueRow(icon: .mealSchedule, title: "Pending Health sync", value: nutritionStore.entriesNeedingHealthSync().count.formatted())
            }
            SettingsHubModule("Maintenance", footer: "Repair replaces nutrition data written by OFJ. Added sugars and trans fat stay in your journal.") {
                SettingsHubActionRow(icon: .reset, title: isSyncing ? "Syncing nutrition to Apple Health" : "Sync missing nutrition") {
                    backfill(force: false)
                }
                .disabled(!healthKitEnabled || isSyncing)
                SettingsHubActionRow(icon: .settings, title: "Repair Apple Health nutrition") {
                    confirmRepair = true
                }
                .disabled(!healthKitEnabled || isSyncing)
            }
        }
        .confirmationDialog("Repair Apple Health Nutrition?", isPresented: $confirmRepair, titleVisibility: .visible) {
            Button("Repair Nutrition History") { backfill(force: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This rewrites Apple Health nutrition data for all OpenFoodJournal entries. It replaces data previously written by this app instead of duplicating it, and does not modify nutrition data from other apps.")
        }
        .alert("Apple Health Sync", isPresented: Binding(get: { resultMessage != nil }, set: { if !$0 { resultMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage ?? "")
        }
    }

    private func backfill(force: Bool) {
        Task {
            isSyncing = true
            defer { isSyncing = false }
            if !healthKit.isAuthorized { await healthKit.requestAuthorization() }
            guard healthKit.isAuthorized else {
                resultMessage = "Apple Health authorization is required before OpenFoodJournal can sync nutrition data."
                return
            }
            let entries = force ? nutritionStore.fetchAllEntries() : nutritionStore.entriesNeedingHealthSync()
            let summary = await healthKit.syncMissingEntries(entries, in: modelContext, force: force)
            resultMessage = force ? "Repair complete. \(summary.message)" : summary.message
        }
    }
}

// MARK: - Privacy & Safety

struct SettingsHubSafetyPage: View {
    var body: some View {
        SettingsHubPage(title: "Privacy & Safety") {
            SettingsHubModule("How your data is handled") {
                SettingsHubNoteRow(icon: .data, text: "Your journal is stored on this device and in your private iCloud account.")
                SettingsHubNoteRow(icon: .key, text: "API keys stay in the iOS Keychain and are never exported.")
                SettingsHubNoteRow(icon: .scan, text: "Sending a photo or nutrition label in Assistant shares it with your selected AI provider.")
                SettingsHubNoteRow(icon: .health, text: "OFJ writes nutrition to Apple Health only when you turn it on.")
                SettingsHubNoteRow(icon: .cloud, text: "Turso mirroring is optional, one-way, and uses your own database.")
                if OFJBuildEnvironment.current == .preview {
                    SettingsHubNoteRow(icon: .buildEnvironment, text: "This Preview build uses a separate app identity and iCloud container. Apple Health is shared across apps, so it stays off unless you confirm.", warning: true)
                }
            }
            SettingsHubModule("Health information") {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        SettingsHubIconView(.info)
                        Text("Not medical advice")
                            .font(.callout.weight(.semibold))
                    }
                    Text("Nutrition values, including AI estimates, are for informational purposes only. Consult a qualified healthcare professional before making dietary changes.")
                        .font(.subheadline)
                        .foregroundStyle(SettingsHubColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                SettingsHubNavigationRow(icon: .info, title: "Sources & disclaimers", route: .disclaimers, identifier: "settings.hub.disclaimers")
            }
            SettingsHubModule {
                SettingsHubLinkRow(icon: .privacy, title: "Privacy policy", destination: URL(string: "https://github.com/kvn8888/OpenFoodJournal/blob/main/PRIVACY.md")!)
            }
        }
    }
}

// MARK: - About

struct SettingsHubAboutPage: View {
    @State private var showOnboarding = false
    @State private var showWhatsNew = false

    var body: some View {
        SettingsHubPage(title: "About") {
            SettingsHubModule {
                SettingsHubActionRow(icon: .about, title: "Show onboarding", tone: .standard, identifier: "settings.hub.about.onboarding") {
                    showOnboarding = true
                }
                SettingsHubActionRow(icon: .whatsNew, title: "What’s New", tone: .standard, identifier: "settings.hub.about.whats-new") {
                    showWhatsNew = true
                }
                SettingsHubValueRow(icon: .info, title: "Version", value: SettingsHubAppInfo.version)
            }
            SettingsHubModule {
                SettingsHubLinkRow(icon: .code, title: "Source code", value: "AGPL-3.0", destination: URL(string: "https://github.com/kvn8888/OpenFoodJournal")!)
                SettingsHubLinkRow(icon: .diagnostics, title: "Report a bug", destination: URL(string: "https://github.com/kvn8888/OpenFoodJournal/issues")!)
            }
        }
        .sheet(isPresented: $showWhatsNew) { WhatsNewSheet() }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView()
        }
    }
}
