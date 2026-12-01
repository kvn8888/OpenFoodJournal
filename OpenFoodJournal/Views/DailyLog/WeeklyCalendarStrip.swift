// Macros — Food Journaling App
// AGPL-3.0 License
//
import SwiftUI

// MARK: - Day Cell State

/// Represents the visual state of a single day cell in the calendar.
/// For past days, includes the calorie progress fraction (0.0–1.0+) and a
/// color derived from how close the user got to their daily goal.
enum DayCellState {
    case selected(progress: Double)  // The currently active/selected day
    case past(progress: Double)      // A past day with logged data
    case future                      // A day in the future (no data yet)

    var isSelected: Bool {
        if case .selected = self { return true }
        return false
    }

    var isFuture: Bool {
        if case .future = self { return true }
        return false
    }

    var progress: Double? {
        switch self {
        case .selected(let progress), .past(let progress):
            progress
        case .future:
            nil
        }
    }

    /// Calendar-only palette: adaptive black below 80%, existing greens near
    /// and at goal, and #D86669 above goal.
    func ringColor(in palette: JournalPalette) -> Color {
        guard let progress else { return .clear }
        return palette.color(.ring, for: OFJColor.journalCalorieState(for: progress))
    }

    /// The fraction (0.0–1.0) of the ring that should be filled.
    /// Capped at 1.0 so the ring never overflows visually.
    var progressFraction: Double {
        min(max(progress ?? 0, 0), 1)
    }

    var accessibilityValue: String {
        switch self {
        case .selected(let progress):
            "Selected, \(Int((progress * 100).rounded())) percent of calorie goal"
        case .past(let progress):
            "\(Int((progress * 100).rounded())) percent of calorie goal"
        case .future:
            "Future date, unavailable"
        }
    }
}

/// The centered capsule selects the Journal day. The three future capsules
/// extend into the trailing margin without becoming selectable scroll targets.
struct WeeklyCalendarStrip: View {
    @Binding var selectedDate: Date
    let calorieProgressByDate: [Date: Double]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var centeredDay: Date?
    @State private var scrollPhase: ScrollPhase = .idle
    @ScaledMetric(relativeTo: .body) private var minimumPitch: CGFloat = 46
    private let calendar = Calendar.current

    private let today: Date
    private let days: [Date]

    init(selectedDate: Binding<Date>, calorieProgressByDate: [Date: Double]) {
        _selectedDate = selectedDate
        self.calorieProgressByDate = calorieProgressByDate
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: AppPresentationDate.now)
        self.today = today
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        let start = calendar.date(byAdding: .weekOfYear, value: -JournalDayData.weeksOfHistory, to: weekStart) ?? today
        let count = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        days = (0...count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        _centeredDay = State(initialValue: calendar.startOfDay(for: selectedDate.wrappedValue))
    }

    var body: some View {
        // Measure the capsule at the current Dynamic Type size.
        DayCellView(date: today, state: .past(progress: 0))
            .hidden()
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { geometry in
                    let pitch = max(minimumPitch, geometry.size.width / 7)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(days, id: \.self) { day in
                                CalendarDayButton(date: day, state: cellState(for: day), selectedDate: $selectedDate)
                                    .frame(width: pitch)
                                    .overlay(alignment: .leading) {
                                        if day == today {
                                            HStack(spacing: 0) {
                                                ForEach(1...3, id: \.self) { offset in
                                                    if let future = calendar.date(byAdding: .day, value: offset, to: today) {
                                                        DayCellView(date: future, state: .future)
                                                            .frame(width: pitch)
                                                    }
                                                }
                                            }
                                            .fixedSize()
                                            .offset(x: pitch)
                                            .allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                        }
                                    }
                                    .id(day)
                            }
                        }
                        .scrollTargetLayout()
                        // Include the end gutters in the content width on the first layout
                        // pass, so even today's (last) target can sit under the pointer.
                        .padding(.horizontal, max(0, (geometry.size.width - pitch) / 2))
                    }
                    .scrollIndicators(.hidden)
                    .defaultScrollAnchor(.trailing, for: .initialOffset)
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.35), location: 0),
                            .init(color: .black, location: 0.12),
                            .init(color: .black, location: 0.88),
                            .init(color: .black.opacity(0.35), location: 1)
                        ], startPoint: .leading, endPoint: .trailing)
                    }
                    .scrollTargetBehavior(.viewAligned(anchor: .center))
                    .scrollPosition(id: $centeredDay, anchor: .center)
                    .onScrollPhaseChange { _, phase in
                        scrollPhase = phase
                        if phase == .idle || phase == .decelerating { selectCenteredDay() }
                    }
                }
            }
            .padding(.top, 16)
            .overlay(alignment: .top) {
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(.orange)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, OFJSpace.s4)
            .onChange(of: centeredDay) {
                if scrollPhase == .interacting || scrollPhase == .decelerating { selectCenteredDay() }
            }
            .onChange(of: selectedDate) {
                let day = calendar.startOfDay(for: selectedDate)
                guard centeredDay != day else { return }
                withAnimation(reduceMotion ? nil : OFJMotion.standardSpring) { centeredDay = day }
            }
            .sensoryFeedback(.selection, trigger: calendar.startOfDay(for: selectedDate))
    }

    private func selectCenteredDay() {
        guard let centeredDay, !calendar.isDate(centeredDay, inSameDayAs: selectedDate) else { return }
        selectedDate = centeredDay
    }

    /// Determines the visual state for a given date.
    /// Computes calorie progress as a fraction of the daily goal.
    private func cellState(for date: Date) -> DayCellState {
        let startOfDate = calendar.startOfDay(for: date)

        // Future days get the dimmed state
        if startOfDate > today {
            return .future
        }

        let progress = calorieProgressByDate[startOfDate] ?? 0

        let startOfSelected = calendar.startOfDay(for: selectedDate)
        if startOfDate == startOfSelected {
            return .selected(progress: progress)
        }

        return .past(progress: progress)
    }
}

// MARK: - Calendar Day Control

/// Owns pointer/press feedback and selection semantics so every date behaves
/// like a real accessible control instead of a tap gesture attached to text.
private struct CalendarDayButton: View {
    let date: Date
    let state: DayCellState
    @Binding var selectedDate: Date

    var body: some View {
        Button {
            selectedDate = date
        } label: {
            DayCellView(date: date, state: state)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(state.isFuture)
        .accessibilityLabel(
            date.formatted(.dateTime.weekday(.wide).month(.wide).day().year())
        )
        .accessibilityValue(state.accessibilityValue)
        .accessibilityHint(
            state.isFuture
                ? "Future dates cannot be selected"
                : "Shows this day in the journal"
        )
        .accessibilityAddTraits(state.isSelected ? .isSelected : [])
    }
}

private struct DayCellView: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let date: Date
    let state: DayCellState

    /// Localized narrow weekday
    private var dayAbbreviation: String {
        date.formatted(.dateTime.weekday(.narrow)).uppercased()
    }

    /// Day-of-month number (e.g. "13", "7")
    private var dayNumber: String {
        date.formatted(.dateTime.day())
    }

    var body: some View {
        VStack(spacing: OFJSpace.s4) {
            // Weekday, date, then the calorie-goal badge.
            Text(dayAbbreviation)
                .font(OFJType.calendarWeekday)
                .foregroundStyle(dayTextColor)

            Text(dayNumber)
                .font(OFJType.calendarDay.monospacedDigit())
                .fontWeight(state.isSelected ? .bold : .medium)
                .foregroundStyle(dateTextColor)
                .transaction { $0.animation = nil }

            ZStack {
                if state.isFuture {
                    Circle()
                        .stroke(
                            Color.secondary.opacity(0.28),
                            style: StrokeStyle(
                                lineWidth: OFJLayout.calendarRingLineWidth,
                                lineCap: .round,
                                dash: [2.5, 4]
                            )
                        )
                } else {
                    Circle()
                        .stroke(
                            Color.secondary.opacity(0.15),
                            lineWidth: OFJLayout.calendarRingLineWidth
                        )

                    // Progress ring — fills clockwise from top.
                    Circle()
                        .trim(from: 0, to: state.progressFraction)
                        .stroke(
                            state.ringColor(in: palette),
                            style: StrokeStyle(
                                lineWidth: OFJLayout.calendarRingLineWidth,
                                lineCap: .round
                            )
                        )
                        .rotationEffect(.degrees(-90))
                        // Data updates animate only the arc/color, without
                        // restarting selection or cross-fading date glyphs.
                        .animation(reduceMotion ? nil : .easeInOut, value: state.progress)
                }

            }
            .frame(
                width: 22,
                height: 22
            )
        }
        .padding(.vertical, OFJSpace.s8)
        .frame(minWidth: 38)
        .background {
            Capsule().fill(Color.primary.opacity(state.isSelected ? 0.14 : 0.065))
        }
    }

    // MARK: - State-Driven Styling

    private var dayTextColor: Color {
        switch state {
        case .selected: .primary
        case .past: .secondary
        case .future: .secondary.opacity(0.42)
        }
    }

    private var dateTextColor: Color {
        switch state {
        case .selected: .accentColor
        case .past: .secondary
        case .future: .secondary.opacity(0.42)
        }
    }
}

// MARK: - Preview

/// The preview supplies the same value input as production, without a database.
@MainActor
private struct CalendarStripPreview: View {
    @State private var date = Date.now

    private var calorieProgressByDate: [Date: Double] {
        guard let weekStart = Calendar.current.dateInterval(
            of: .weekOfYear,
            for: date
        )?.start else {
            return [:]
        }

        let progress = [0.38, 0.64, 0.81, 0.97, 1.08, 0.9, 0.0]
        return Dictionary(uniqueKeysWithValues: progress.enumerated().compactMap { offset, value in
            Calendar.current.date(byAdding: .day, value: offset, to: weekStart)
                .map { (Calendar.current.startOfDay(for: $0), value) }
        })
    }

    var body: some View {
        WeeklyCalendarStrip(
            selectedDate: $date,
            calorieProgressByDate: calorieProgressByDate
        )
            .padding()
    }
}

private struct CalendarStateMatrixPreview: View {
    @State private var selectedDate = Date.now

    private var samples: [(Date, DayCellState)] {
        let calendar = Calendar.current
        return [
            (selectedDate, .selected(progress: 0.72)),
            (calendar.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate, .past(progress: 0.99)),
            (calendar.date(byAdding: .day, value: -2, to: selectedDate) ?? selectedDate, .past(progress: 1.12)),
            (calendar.date(byAdding: .day, value: 1, to: selectedDate) ?? selectedDate, .future),
        ]
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                CalendarDayButton(
                    date: sample.0,
                    state: sample.1,
                    selectedDate: $selectedDate
                )
                .frame(maxWidth: .infinity)
            }
        }
        .padding(OFJSpace.s16)
    }
}

#Preview("Calendar Strip") {
    CalendarStripPreview()
}

#Preview("Calendar States · Light") {
    CalendarStateMatrixPreview()
        .preferredColorScheme(.light)
}

#Preview("Calendar States · Dark") {
    CalendarStateMatrixPreview()
        .preferredColorScheme(.dark)
}

#Preview("Calendar States · Accessibility Type") {
    CalendarStateMatrixPreview()
        .environment(\.dynamicTypeSize, .accessibility3)
}
