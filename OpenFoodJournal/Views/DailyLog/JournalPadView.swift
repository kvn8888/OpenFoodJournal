// OpenFoodJournal — experimental iPad Journal designs
// AGPL-3.0 License
//
// Focus and Table share a date header, a row of macro cards and one food
// control. Both read the same render-time totals as the current design.

import SwiftUI
import SwiftData

/// One logged food with its amount of the chosen nutrient.
struct JournalPadFood: Identifiable {
    let entry: NutritionEntry
    let value: Double
    var id: UUID { entry.id }

    static func make(log: DailyLog?, nutrientID: String) -> [JournalPadFood] {
        (log?.safeEntries ?? [])
            .sorted { ($0.timestamp, $0.id.uuidString) < ($1.timestamp, $1.id.uuidString) }
            .map { entry in
                JournalPadFood(
                    entry: entry,
                    value: JournalNutrientGoal.value(for: nutrientID, in: JournalDayTotals(entries: [entry]))
                )
            }
    }
}

/// Callbacks from the designs to the sheets `DailyLogView` owns.
struct JournalPadActions {
    let edit: (NutritionEntry) -> Void
    let delete: (NutritionEntry) -> Void
    let add: (MealType) -> Void
    let logSuggestion: (SavedFood, ShelfRecommendation) -> Void
}

extension JournalNutrientGoal {
    /// Card headline split so the number can lead: ("47", "g left").
    var cardAmount: (value: String, caption: String) {
        let suffix = unit == "kcal" ? "" : "\(unit) "
        guard hasGoal else { return (Self.short(value), unit) }
        return isOver
            ? (Self.short(value - goal), "\(suffix)over")
            : (Self.short(max(0, remaining)), "\(suffix)left")
    }

    /// Whole numbers stay whole: "8", not "8.0".
    static func short(_ value: Double) -> String {
        guard value.isFinite else { return "—" }
        return value.formatted(.number.precision(.fractionLength(0...(abs(value) < 10 ? 1 : 0))))
    }

    func amount(_ value: Double) -> String { "\(Self.short(value)) \(unit)" }

    /// Six cards share one row, so the longest tracked name is shortened.
    var cardLabel: String { label == "Dietary Fiber" ? "Fiber" : label }

    /// Lowercased for use inside a sentence, keeping "vitamin C" and "B12".
    var sentenceName: String {
        label.split(separator: " ").map { word in
            word.count == 1 || word.contains(where: \.isNumber) ? String(word) : word.lowercased()
        }.joined(separator: " ")
    }

    /// The bright ring colors are too light for small text on white.
    func textColor(in scheme: ColorScheme) -> Color {
        scheme == .dark ? color.mix(with: .white, by: 0.3) : color.mix(with: .black, by: 0.38)
    }
}

enum JournalPadSentence {
    static func mostAdded(_ foods: [JournalPadFood], nutrient: JournalNutrientGoal) -> String {
        guard !foods.isEmpty else { return "Nothing logged yet" }
        let top = foods.map(\.value).max() ?? 0
        guard top > 0 else { return "No \(nutrient.sentenceName) logged yet" }
        let leaders = foods.filter { $0.value == top }
        guard leaders.count == 1, let leader = leaders.first else {
            return "\(leaders.count) foods tied for the most \(nutrient.sentenceName)"
        }
        return "\(leader.entry.name) added the most \(nutrient.sentenceName)"
    }
}

// MARK: - Page

struct JournalPadView: View {
    let design: JournalPadDesign
    let arrangement: JournalTableArrangement
    @Binding var selectedDate: Date
    @Binding var nutrientID: String
    let log: DailyLog?
    let totals: JournalDayTotals
    let progressByDate: [Date: Double]
    let actions: JournalPadActions

    @Environment(UserGoals.self) private var goals
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query private var preferences: [Preferences]

    var body: some View {
        let calories = JournalNutrientCatalog.calories(totals: totals, goals: goals)
        let nutrients = [calories] + JournalNutrientCatalog.tracked(
            slotIDs: JournalNutrientCatalog.slotIDs(preferences.first), totals: totals, goals: goals
        )
        let nutrient = nutrients.first { $0.id == nutrientID } ?? calories
        let foods = JournalPadFood.make(log: log, nutrientID: nutrient.id)

        GeometryReader { proxy in
            let size = proxy.size
            if design == .table, arrangement == .sideCards, !dynamicTypeSize.isAccessibilitySize {
                sideCards(nutrients: nutrients, nutrient: nutrient, foods: foods, size: size)
            } else {
                stackedPage(nutrients: nutrients, nutrient: nutrient, foods: foods, size: size)
            }
        }
        .background {
            if nutrient.id != calories.id {
                JournalNutrientBackground(color: nutrient.color)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.pad.\(design.rawValue)")
    }

    private func stackedPage(
        nutrients: [JournalNutrientGoal], nutrient: JournalNutrientGoal,
        foods: [JournalPadFood], size: CGSize
    ) -> some View {
        let width = size.width - JournalPadMetrics.margin * 2
        // Date row, card row and their gaps. The page scrolls when text needs more.
        let height = max(420, size.height - 200)
        return ScrollView {
            VStack(spacing: OFJSpace.s16) {
                JournalPadHeader(selectedDate: $selectedDate, progressByDate: progressByDate, width: width)
                JournalPadCardRow(nutrients: nutrients, selectedID: $nutrientID, width: width)
                Group {
                    switch (design, arrangement) {
                    case (.focus, _):
                        JournalFocusDay(
                            date: selectedDate, nutrient: nutrient, foods: foods, actions: actions,
                            width: width, height: height, isWide: JournalPadMetrics.isWide(size)
                        )
                    case (_, .bySize):
                        JournalTableBySize(
                            nutrient: nutrient, foods: foods, actions: actions,
                            width: width, height: height, isWide: JournalPadMetrics.isWide(size)
                        )
                    default:
                        JournalTableByMeal(
                            nutrient: nutrient, foods: foods, actions: actions, width: width, height: height
                        )
                    }
                }
                .frame(minHeight: height, alignment: .top)
                JournalPadFooter(date: selectedDate, onLog: actions.logSuggestion)
            }
            .padding(.horizontal, JournalPadMetrics.margin)
            .padding(.bottom, OFJSpace.s24)
        }
        .scrollIndicators(.hidden)
    }

    /// The cards stay in place while the meals scroll.
    private func sideCards(
        nutrients: [JournalNutrientGoal], nutrient: JournalNutrientGoal,
        foods: [JournalPadFood], size: CGSize
    ) -> some View {
        let wide = JournalPadMetrics.isWide(size)
        let cardWidth: CGFloat = wide ? 270 : 210
        let width = size.width - JournalPadMetrics.margin * 2
        return VStack(spacing: OFJSpace.s8) {
            JournalPadHeader(selectedDate: $selectedDate, progressByDate: progressByDate, width: width)
                .padding(.horizontal, JournalPadMetrics.margin)
            HStack(alignment: .top, spacing: OFJSpace.s24) {
                ScrollView {
                    JournalPadCardColumn(nutrients: nutrients, selectedID: $nutrientID)
                        .padding(OFJSpace.s12)
                        .frame(minHeight: max(0, size.height - 110), alignment: .top)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .frame(width: cardWidth)
                ScrollView {
                    VStack(spacing: OFJSpace.s16) {
                        JournalTableRows(
                            nutrient: nutrient, foods: foods, actions: actions,
                            width: width - cardWidth - OFJSpace.s24, height: size.height - 130, isWide: wide
                        )
                        JournalPadFooter(date: selectedDate, onLog: actions.logSuggestion)
                    }
                    .padding(.bottom, OFJSpace.s24)
                }
                .scrollIndicators(.hidden)
            }
            .padding(.leading, JournalPadMetrics.margin - OFJSpace.s12)
            .padding(.trailing, JournalPadMetrics.margin)
        }
    }
}

/// Same shape as `JournalCalorieBackground`, tinted by the chosen nutrient.
private struct JournalNutrientBackground: View {
    let color: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            colorScheme == .dark ? Color(red: 0.035, green: 0.035, blue: 0.04) : Color.white
            RadialGradient(
                colors: [color.opacity(colorScheme == .dark ? 0.24 : 0.2), .clear],
                center: UnitPoint(x: 0.5, y: 0.15), startRadius: 16, endRadius: 900
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - Header

private struct JournalPadHeader: View {
    @Binding var selectedDate: Date
    let progressByDate: [Date: Double]
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize || width < 660
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: OFJSpace.s24))
        layout {
            Text(selectedDate, format: width < 860 && !stacked
                 ? .dateTime.weekday(.abbreviated).month(.abbreviated).day()
                 : .dateTime.weekday(.wide).month(.wide).day())
                .font(.largeTitle.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("journal.pad.date")
            WeeklyCalendarStrip(selectedDate: $selectedDate, calorieProgressByDate: progressByDate)
                .frame(maxWidth: stacked ? .infinity : 460)
                .fixedSize(horizontal: false, vertical: true)
                // The date sits inside a fixed ring; larger text would replace it
                // with an ellipsis. VoiceOver still reads the full date.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

// MARK: - Macro cards

private struct JournalPadCardRow: View {
    let nutrients: [JournalNutrientGoal]
    @Binding var selectedID: String
    let width: CGFloat
    @ScaledMetric(relativeTo: .headline) private var minimumWidth: CGFloat = 146
    @Namespace private var selection

    var body: some View {
        let columns = JournalPadMetrics.cardColumns(
            count: nutrients.count, width: width, minimum: minimumWidth, spacing: OFJSpace.s8
        )
        VStack(spacing: OFJSpace.s8) {
            ForEach(Array(JournalPadMetrics.chunked(nutrients, into: columns).enumerated()), id: \.offset) { _, row in
                HStack(spacing: OFJSpace.s8) {
                    ForEach(row) { nutrient in
                        JournalPadCard(
                            nutrient: nutrient, selectedID: $selectedID, selection: selection,
                            ring: width / CGFloat(columns) > 190 ? 54 : 42
                        )
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Daily goals")
    }
}

private struct JournalPadCardColumn: View {
    let nutrients: [JournalNutrientGoal]
    @Binding var selectedID: String
    @Namespace private var selection

    var body: some View {
        VStack(spacing: OFJSpace.s8) {
            ForEach(nutrients) { nutrient in
                JournalPadCard(nutrient: nutrient, selectedID: $selectedID, selection: selection, ring: 64)
                    .frame(maxHeight: .infinity)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Daily goals")
    }
}

private struct JournalPadCard: View {
    let nutrient: JournalNutrientGoal
    @Binding var selectedID: String
    let selection: Namespace.ID
    let ring: CGFloat
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSelected: Bool { nutrient.id == selectedID }

    var body: some View {
        let amount = nutrient.cardAmount
        Button {
            withAnimation(reduceMotion ? nil : OFJMotion.standardSpring) { selectedID = nutrient.id }
        } label: {
            HStack(spacing: ring > 50 ? OFJSpace.s12 : OFJSpace.s8) {
                ZStack {
                    Circle().stroke(nutrient.color.opacity(0.22), lineWidth: ring * 0.15)
                    Circle()
                        .trim(from: 0, to: min(1, nutrient.progress))
                        .stroke(nutrient.color, style: StrokeStyle(lineWidth: ring * 0.15, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(ring * 0.075)
                .frame(width: ring, height: ring)
                VStack(alignment: .leading, spacing: 0) {
                    Text(nutrient.cardLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("\(Text(amount.value).font(.title3.bold())) \(Text(amount.caption).font(.footnote.weight(.semibold)).foregroundStyle(.secondary))")
                        .monospacedDigit()
                        .contentTransition(.numericText(value: nutrient.remaining))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ring > 50 ? OFJSpace.s12 : OFJSpace.s8)
            .padding(.vertical, OFJSpace.s12)
            .frame(maxWidth: .infinity, minHeight: OFJLayout.minimumHitTarget)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(colorScheme == .dark ? Color(white: 0.2) : .white)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.1), radius: 14, y: 8)
                        .matchedGeometryEffect(id: "selected-card", in: selection)
                }
            }
            .contentShape(.rect(cornerRadius: 26))
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nutrient.accessibilitySummary)
        .accessibilityHint("Shows how much \(nutrient.sentenceName) each food added.")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("journal.goal.\(nutrient.id)")
    }
}

// MARK: - Food

/// The generated picture at full size, or the food's emoji, or a plain symbol.
struct JournalPadFoodArt: View {
    let side: CGFloat
    @Query private var candidates: [SavedFood]
    @AppStorage(JournalAppearanceSettings.showFoodImagesKey) private var showFoodImages = JournalAppearanceSettings.defaultShowFoodImages
    private let entryID: UUID
    private let savedFoodID: UUID?

    init(entry: NutritionEntry, side: CGFloat) {
        self.side = side
        entryID = entry.id
        savedFoodID = entry.savedFoodID
        _candidates = Query(filter: JournalFoodImageLookup.predicate(entryID: entry.id, savedFoodID: entry.savedFoodID))
    }

    var body: some View {
        ZStack {
            if let image {
                if Self.isOpaque(image) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: side, height: side)
                        .clipShape(.circle)
                } else {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else if let emoji = candidates.lazy.compactMap(\.normalizedEmoji).first {
                Text(emoji).font(.system(size: side * 0.8))
                    .minimumScaleFactor(0.5)
            } else {
                Image(systemName: "fork.knife")
                    .font(.system(size: side * 0.32))
                    .foregroundStyle(.secondary)
                    .frame(width: side * 0.86, height: side * 0.86)
                    .background(Color.primary.opacity(0.06), in: .circle)
            }
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.14), radius: side * 0.07, y: side * 0.07)
        .accessibilityHidden(true)
    }

    private var image: UIImage? {
        guard showFoodImages else { return nil }
        return JournalFoodImageLookup.food(in: candidates, entryID: entryID, savedFoodID: savedFoodID)?
            .generatedIconImageData.flatMap(UIImage.init(data:))
    }

    /// Older pictures and failed cutouts have a background, so they stay round.
    static func isOpaque(_ image: UIImage) -> Bool {
        switch image.cgImage?.alphaInfo {
        case .none?, .noneSkipFirst?, .noneSkipLast?: true
        default: false
        }
    }
}

extension VerticalAlignment {
    private enum FoodBase: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.bottom] }
    }
    /// The line food stands on. Names of any length hang below it.
    static let foodBase = VerticalAlignment(FoodBase.self)
}

/// Tap for macros, Edit and Delete; long-press for the usual Journal menu.
struct JournalPadFoodButton: View {
    enum Style {
        case plate(side: CGFloat, width: CGFloat, showsTime: Bool)
        case row
    }

    let food: JournalPadFood
    let nutrient: JournalNutrientGoal
    let style: Style
    let actions: JournalPadActions

    private enum Pending { case edit, delete }
    @State private var showsDetail = false
    @State private var pending: Pending?
    @Environment(\.colorScheme) private var colorScheme

    private var entry: NutritionEntry { food.entry }
    private var time: String { entry.timestamp.formatted(date: .omitted, time: .shortened) }

    var body: some View {
        Button { showsDetail = true } label: { label.contentShape(.rect) }
            .buttonStyle(.plain)
            .hoverEffect(.lift)
            .modifier(JournalEntryMenu(entry: entry, onSelect: actions.edit, onDelete: actions.delete))
            .popover(isPresented: $showsDetail) {
                JournalPadFoodDetail(entry: entry, time: time) { pending = .edit; showsDetail = false }
                    onDelete: { pending = .delete; showsDetail = false }
                    .presentationCompactAdaptation(.popover)
                    // Present or delete only after the popover has let go of the entry.
                    .onDisappear {
                        defer { pending = nil }
                        switch pending {
                        case .edit: actions.edit(entry)
                        case .delete: actions.delete(entry)
                        case nil: break
                        }
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Shows macros, Edit and Delete.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "Edit") { actions.edit(entry) }
            .accessibilityAction(named: "Delete") { actions.delete(entry) }
            .accessibilityIdentifier("journal.pad.food.\(entry.id.uuidString)")
    }

    private var accessibilityLabel: String {
        let spoken = "\(JournalNutrientGoal.short(food.value)) \(JournalNutrientGoal.spokenUnit(nutrient.unit))"
        let amount = nutrient.unit == "kcal" ? spoken : "\(spoken) of \(nutrient.sentenceName)"
        return "\(entry.name), \(entry.mealType.rawValue), \(time), \(amount)"
    }

    @ViewBuilder
    private var label: some View {
        switch style {
        case let .plate(side, width, showsTime):
            VStack(spacing: OFJSpace.s2) {
                JournalPadFoodArt(entry: entry, side: side)
                    .alignmentGuide(.foodBase) { $0[.bottom] }
                    .padding(.bottom, OFJSpace.s6)
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                amount
                if showsTime {
                    Text(time).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(width: width)
        case .row:
            HStack(spacing: OFJSpace.s14) {
                JournalPadFoodArt(entry: entry, side: 60)
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text(entry.name).font(.body.weight(.semibold)).lineLimit(2)
                    Text("\(entry.mealType.rawValue), \(time)")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: OFJSpace.s8)
                amount.layoutPriority(1)
            }
            .padding(.vertical, OFJSpace.s8)
        }
    }

    private var amount: some View {
        Text(nutrient.amount(food.value))
            .font(.subheadline.bold().monospacedDigit())
            .foregroundStyle(nutrient.textColor(in: colorScheme))
            .contentTransition(.numericText(value: food.value))
    }
}

private struct JournalPadFoodDetail: View {
    let entry: NutritionEntry
    let time: String
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s14) {
            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                if let brand = entry.brand, !brand.isEmpty {
                    Text(brand).font(.caption).foregroundStyle(.secondary)
                }
                Text(entry.name).font(.headline)
                Text("\(entry.mealType.rawValue), \(time)").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                Text(JournalNutrientGoal.short(entry.calories) + " kcal")
                    .font(.title3.bold().monospacedDigit())
                Spacer(minLength: OFJSpace.s16)
                FoodMacroPill(protein: entry.protein, carbs: entry.carbs, fat: entry.fat)
            }
            HStack(spacing: OFJSpace.s12) {
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.bordered)
                    .tint(.red)
                    .accessibilityIdentifier("journal.pad.food.delete")
                Button(action: onEdit) { Text("Edit").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("journal.pad.food.edit")
            }
            .controlSize(.large)
        }
        .padding(OFJSpace.s16)
        .frame(minWidth: 290, maxWidth: 360)
    }
}

/// An empty plate that starts logging to one specific meal.
struct JournalPadAddPlate: View {
    let meal: MealType
    let nutrient: JournalNutrientGoal
    let side: CGFloat
    let actions: JournalPadActions
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button { actions.add(meal) } label: {
            Text("Add\n\(meal.rawValue.lowercased())")
                .font(.subheadline.bold())
                .multilineTextAlignment(.center)
                .foregroundStyle(nutrient.textColor(in: colorScheme))
                .minimumScaleFactor(0.6)
                .padding(side * 0.14)
                .frame(width: side, height: side)
                .background {
                    Circle().fill(nutrient.color.opacity(0.1))
                    Circle().inset(by: side * 0.12)
                        .fill(colorScheme == .dark ? Color.black.opacity(0.35) : .white.opacity(0.85))
                    Circle().strokeBorder(nutrient.color.opacity(0.45), lineWidth: 1.5)
                }
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .hoverEffect(.lift)
        .alignmentGuide(.foodBase) { $0[.bottom] }
        .accessibilityLabel("Add \(meal.rawValue.lowercased())")
        .accessibilityHint("Opens your saved foods and logs to \(meal.rawValue.lowercased()).")
        .accessibilityIdentifier("journal.pad.add.\(meal.rawValue.lowercased())")
    }
}

// MARK: - Footer

/// Shelf fits and the full nutrient list, below the day's food.
private struct JournalPadFooter: View {
    let date: Date
    let onLog: (SavedFood, ShelfRecommendation) -> Void

    var body: some View {
        VStack(spacing: OFJSpace.s12) {
            JournalShelfFitsCard(date: date, onLog: onLog)
            JournalAllNutrientsLink(date: date)
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }
}
