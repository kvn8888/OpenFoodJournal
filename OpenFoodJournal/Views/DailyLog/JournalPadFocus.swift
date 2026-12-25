// OpenFoodJournal — Focus: one nutrient at a time on the iPad Journal
// AGPL-3.0 License

import SwiftUI

struct JournalFocusDay: View {
    let date: Date
    let nutrient: JournalNutrientGoal
    let foods: [JournalPadFood]
    let actions: JournalPadActions
    let width: CGFloat
    let height: CGFloat
    let isWide: Bool

    var body: some View {
        if isWide {
            HStack(alignment: .top, spacing: OFJSpace.s24) {
                hero(gauge: min(440, height * 0.56, width * 0.36))
                    .frame(maxWidth: .infinity)
                foodCard(columns: 1).frame(width: min(480, width * 0.37))
            }
        } else {
            VStack(spacing: OFJSpace.s24) {
                hero(gauge: min(420, height * 0.4, width * 0.6))
                foodCard(columns: width >= 760 ? 2 : 1)
            }
        }
    }

    private var isToday: Bool { Calendar.current.isDate(date, inSameDayAs: AppPresentationDate.now) }

    private var headline: String {
        guard nutrient.hasGoal else { return "\(nutrient.amount(nutrient.value)) of \(nutrient.sentenceName) logged" }
        let day = isToday ? "today’s" : "the day’s"
        return "\(Int((nutrient.progress * 100).rounded()))% of \(day) \(nutrient.sentenceName) logged"
    }

    private var detail: String {
        let amount = nutrient.hasGoal
            ? "\(JournalNutrientGoal.short(nutrient.value)) of \(nutrient.amount(nutrient.goal)). " : ""
        return "\(amount)\(JournalPadSentence.mostAdded(foods, nutrient: nutrient))."
    }

    private func hero(gauge: CGFloat) -> some View {
        VStack(spacing: OFJSpace.s8) {
            JournalFocusGauge(nutrient: nutrient, side: gauge)
            Text(headline)
                .font(.largeTitle.bold())
                .contentTransition(.numericText(value: nutrient.progress))
            Text(detail)
                .font(.title3.monospacedDigit())
                .foregroundStyle(.secondary)
            JournalFocusTimeline(nutrient: nutrient, foods: foods)
                .frame(maxWidth: 640)
                .padding(.top, OFJSpace.s16)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("journal.pad.focus.hero")
    }

    private func foodCard(columns: Int) -> some View {
        let next = JournalPadMetrics.nextMeal(logged: Set(foods.map(\.entry.mealType)))
        return VStack(spacing: 0) {
            if foods.isEmpty {
                Text("Nothing logged yet")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: OFJSpace.s24), count: columns), spacing: 0
            ) {
                ForEach(Array(foods.enumerated()), id: \.element.id) { index, food in
                    // The last grid row ends the card unless an "Add" row follows.
                    let endsCard = next == nil && index >= (foods.count - 1) / columns * columns
                    JournalPadFoodButton(food: food, nutrient: nutrient, style: .row, actions: actions)
                        .overlay(alignment: .bottom) { if !endsCard { Divider() } }
                }
            }
            if let next {
                Button { actions.add(next) } label: {
                    HStack(spacing: OFJSpace.s14) {
                        Image(systemName: next.systemImage)
                            .font(.title)
                            .foregroundStyle(nutrient.color)
                            .frame(width: 60, height: 60)
                        VStack(alignment: .leading, spacing: OFJSpace.s2) {
                            Text(next.rawValue).font(.body.weight(.semibold))
                            Text("Nothing logged yet").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: OFJSpace.s8)
                        Text("Add")
                            .font(.subheadline.bold())
                            .padding(.horizontal, OFJSpace.s16)
                            .padding(.vertical, OFJSpace.s8)
                            .background(nutrient.color.opacity(0.22), in: .capsule)
                    }
                    .padding(.vertical, OFJSpace.s8)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Add \(next.rawValue.lowercased())")
                .accessibilityHint("Nothing logged yet. Opens your saved foods.")
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("journal.pad.add.\(next.rawValue.lowercased())")
            }
        }
        .padding(.horizontal, OFJSpace.s20)
        .padding(.vertical, OFJSpace.s8)
        .modifier(JournalOverviewSurface())
    }
}

private struct JournalFocusGauge: View {
    let nutrient: JournalNutrientGoal
    let side: CGFloat
    /// Fraction of the circle the gauge covers; the gap sits at the bottom.
    private let sweep = 0.72

    var body: some View {
        let amount = nutrient.cardAmount
        let line = side * 0.088
        ZStack {
            Circle()
                .fill(nutrient.color.opacity(0.28))
                .frame(width: side * 0.6, height: side * 0.6)
                .blur(radius: side * 0.15)
            arc(to: 1, line: line).foregroundStyle(nutrient.color.opacity(0.18))
            arc(to: min(1, nutrient.progress), line: line).foregroundStyle(nutrient.color.gradient)
            VStack(spacing: 0) {
                Text(amount.value)
                    .font(.system(size: side * 0.25, weight: .bold, design: .rounded))
                    .contentTransition(.numericText(value: nutrient.remaining))
                Text(nutrient.unit == "kcal" && nutrient.hasGoal ? "kcal \(amount.caption)" : amount.caption)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: side * 0.68)
        }
        .frame(width: side, height: side)
        // The open bottom of the ring needs no space of its own.
        .padding(.bottom, -side * 0.12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nutrient.accessibilitySummary)
        .accessibilityIdentifier("journal.pad.focus.gauge")
    }

    private func arc(to progress: Double, line: CGFloat) -> some View {
        Circle()
            .trim(from: 0, to: sweep * progress)
            .stroke(style: StrokeStyle(lineWidth: line, lineCap: .round))
            .rotationEffect(.degrees(90 + (1 - sweep) * 180))
            .padding(line / 2)
    }
}

/// When the chosen nutrient was eaten, in half-hour bars.
private struct JournalFocusTimeline: View {
    let nutrient: JournalNutrientGoal
    let foods: [JournalPadFood]

    var body: some View {
        let calendar = Calendar.current
        let bars = JournalPadMetrics.halfHourTotals(foods.map { food in
            let parts = calendar.dateComponents([.hour, .minute], from: food.entry.timestamp)
            return (minuteOfDay: (parts.hour ?? 0) * 60 + (parts.minute ?? 0), value: food.value)
        })
        let first = min(6, (bars.first?.slot ?? 12) / 2)
        let last = max(22, ((bars.last?.slot ?? 0) + 2) / 2)
        let top = bars.map(\.value).max() ?? 1
        VStack(spacing: OFJSpace.s6) {
            GeometryReader { proxy in
                ForEach(bars, id: \.slot) { bar in
                    let tall = max(8, proxy.size.height * CGFloat(bar.value / top))
                    let progress = (Double(bar.slot) / 2 - Double(first)) / Double(last - first)
                    UnevenRoundedRectangle(topLeadingRadius: 8, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 8)
                        .fill(nutrient.color.gradient)
                        .frame(width: 16, height: tall)
                        .position(x: 8 + (proxy.size.width - 16) * CGFloat(progress), y: proxy.size.height - tall / 2)
                }
            }
            .frame(height: 110)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.primary.opacity(0.14)).frame(height: 1) }
            HStack {
                ForEach(0..<5, id: \.self) { index in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(hourLabel(Double(first) + Double(last - first) * Double(index) / 4))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(bars.isEmpty
            ? "No \(nutrient.sentenceName) logged yet"
            : "When you ate: " + bars.map { "\(nutrient.amount($0.value)) at \(hourLabel(Double($0.slot) / 2))" }.joined(separator: ", "))
    }

    private func hourLabel(_ hour: Double) -> String {
        let minutes = Int((hour * 60).rounded())
        let start = Calendar.current.startOfDay(for: AppPresentationDate.now)
        guard let time = Calendar.current.date(bySettingHour: min(23, minutes / 60), minute: minutes / 60 > 23 ? 59 : minutes % 60, second: 0, of: start) else { return "" }
        return minutes % 60 == 0 || minutes / 60 > 23
            ? time.formatted(.dateTime.hour())
            : time.formatted(date: .omitted, time: .shortened)
    }
}
