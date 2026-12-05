// OpenFoodJournal — Assistant transcript dates and send-time peek (Preview/Debug only)
// AGPL-3.0 License
//
// Two small, independent pieces of transcript chrome:
//
// • One centered day header per calendar day, but only once a thread has
//   history from an earlier day. A thread that lives entirely in today never
//   shows a header, and no header ever repeats for the same day, even when
//   CloudKit merges or clock changes leave timestamps slightly out of order.
// • An iMessage-style peek: dragging the transcript leftward slides the
//   user's bubbles aside and reveals each message's send time at the
//   trailing edge. Releasing springs everything back.
//
// Everything that decides what to show is a pure function of the messages,
// `now`, and an explicit calendar (time zone) and locale so it can be tested
// across midnight, time zones, and locales without a device.

import Combine
import SwiftUI
import UIKit

enum AssistantHistoryFeature {
    static func isEnabled(in _: OFJBuildEnvironment? = nil) -> Bool {
        true
    }
}

// MARK: - Day headers

nonisolated enum AssistantTranscriptDates {
    /// Which displayed rows start a new calendar day, keyed by row ID with
    /// the start of that day as the value. Rows must be supplied in
    /// transcript order.
    ///
    /// - A thread whose every row falls on today's date gets no headers.
    /// - Otherwise each calendar day gets exactly one header, placed on the
    ///   first row that moves the transcript onto a *later* day. A row whose
    ///   timestamp is earlier than the day already shown (a merge or clock
    ///   skew) stays under the current header instead of reopening a day.
    static func headers(
        for rows: [(id: UUID, date: Date)],
        now: Date,
        calendar: Calendar
    ) -> [UUID: Date] {
        guard !rows.isEmpty else { return [:] }
        let today = calendar.startOfDay(for: now)
        let hasHistory = rows.contains { calendar.startOfDay(for: $0.date) != today }
        guard hasHistory else { return [:] }

        var result: [UUID: Date] = [:]
        var shownDay: Date?
        for row in rows {
            let day = calendar.startOfDay(for: row.date)
            if let shownDay, day <= shownDay { continue }
            result[row.id] = day
            shownDay = day
        }
        return result
    }

    /// Localized header text: "Today", "Yesterday", a weekday within the
    /// last week, a short month-day this year, and the year otherwise.
    static func headerTitle(
        for day: Date,
        now: Date,
        calendar: Calendar,
        locale: Locale
    ) -> String {
        let start = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: now)
        let daysAgo = calendar.dateComponents([.day], from: start, to: today).day ?? 0

        if daysAgo == 0 || daysAgo == 1 {
            return relativeDayTitle(daysAgo: daysAgo, calendar: calendar, locale: locale)
        }

        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        if daysAgo > 1 && daysAgo < 7 {
            style = style.weekday(.wide)
        } else if calendar.component(.year, from: start) == calendar.component(.year, from: today) {
            style = style.weekday(.abbreviated).month(.abbreviated).day()
        } else {
            style = style.month(.abbreviated).day().year()
        }
        return start.formatted(style)
    }

    /// Format the already resolved calendar-day offset, not a Date relative
    /// to the real wall clock. Both the transcript and sidebar use their
    /// injected reference date, even across midnight or a DST boundary.
    static func relativeDayTitle(daysAgo: Int, calendar: Calendar, locale: Locale) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.dateTimeStyle = .named
        formatter.formattingContext = .beginningOfSentence
        return formatter.localizedString(from: DateComponents(day: -daysAgo))
    }

    /// Short send time ("9:41 AM", "21:41") in the given locale/time zone.
    static func timeLabel(for date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .hour().minute()
        )
    }

    /// Full spoken timestamp for VoiceOver, where the peek gesture is not
    /// available.
    static func accessibilityLabel(for date: Date, calendar: Calendar, locale: Locale) -> String {
        date.formatted(
            Date.FormatStyle(date: .complete, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        )
    }

    /// The SwiftUI environment's calendar carrying the environment's time
    /// zone, so day boundaries follow the device rather than UTC.
    static func calendar(_ calendar: Calendar, timeZone: TimeZone) -> Calendar {
        var result = calendar
        result.timeZone = timeZone
        return result
    }
}

// MARK: - Send-time peek

nonisolated enum AssistantTimestampPeek {
    /// How far user bubbles move aside at full reveal. User rows keep a
    /// 40 pt leading spacer inside 16 pt margins, so even the widest bubble
    /// stays on screen.
    static let revealDistance: CGFloat = 52
    /// The time sits this far into the row's trailing margin at full reveal.
    static let trailingInset: CGFloat = 8
    /// Received (model) bubbles are wide; they shift only a little so their
    /// trailing edge clears the time without leaving the screen.
    static let receivedShare: CGFloat = 0.28

    /// Finger travel (positive = leftward) to reveal distance, with rubber
    /// banding past the time column.
    static func reveal(forDrag distance: CGFloat) -> CGFloat {
        guard distance.isFinite, distance > 0 else { return 0 }
        guard distance > revealDistance else { return distance }
        let overshoot = distance - revealDistance
        return revealDistance + overshoot * 18 / (overshoot + 60)
    }

    static func timeOpacity(_ reveal: CGFloat) -> Double {
        Double(min(1, max(0, (reveal - 12) / (revealDistance - 12))))
    }

    static let releaseAnimation = Animation.spring(response: 0.32, dampingFraction: 0.86)
}

private struct AssistantTimestampRevealKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// Leftward peek distance shared by every transcript row.
    var assistantTimestampReveal: CGFloat {
        get { self[AssistantTimestampRevealKey.self] }
        set { self[AssistantTimestampRevealKey.self] = newValue }
    }
}

/// Applied to a full-width message row. Only this modifier reads the peek
/// distance, so a drag re-evaluates the small overlay rather than bubbles.
struct AssistantTimestampPeekRow: ViewModifier {
    let date: Date
    let isUser: Bool

    @Environment(\.assistantTimestampReveal) private var reveal
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let shift = isUser ? reveal : reveal * AssistantTimestampPeek.receivedShare
        content
            .offset(x: -shift)
            .overlay(alignment: .trailing) {
                if reveal > 0.5 {
                    let zoned = AssistantTranscriptDates.calendar(calendar, timeZone: timeZone)
                    Text(AssistantTranscriptDates.timeLabel(for: date, calendar: zoned, locale: locale))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .offset(x: AssistantTimestampPeek.revealDistance - min(reveal, AssistantTimestampPeek.revealDistance) + AssistantTimestampPeek.trailingInset)
                        .opacity(AssistantTimestampPeek.timeOpacity(reveal))
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// VoiceOver exposes each bubble's full send time as custom content.
struct AssistantTimestampAccessibility: ViewModifier {
    let date: Date
    var enabled = AssistantHistoryFeature.isEnabled()

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        if enabled {
            let zoned = AssistantTranscriptDates.calendar(calendar, timeZone: timeZone)
            content.accessibilityCustomContent(
                Text("Sent"),
                Text(AssistantTranscriptDates.accessibilityLabel(for: date, calendar: zoned, locale: locale))
            )
        } else {
            content
        }
    }
}

/// Centered, quiet day label between turns from different days.
struct AssistantDayHeader: View {
    let day: Date
    let now: Date

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    var body: some View {
        let zoned = AssistantTranscriptDates.calendar(calendar, timeZone: timeZone)
        Text(AssistantTranscriptDates.headerTitle(for: day, now: now, calendar: zoned, locale: locale))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, OFJSpace.s8)
            .padding(.bottom, OFJSpace.s2)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("assistant.dayHeader")
    }
}

// MARK: - Current day

extension View {
    /// Keeps `now` current across midnight and clock or time-zone changes so
    /// "Today"/"Yesterday" labels roll over while the screen stays open.
    func assistantTracksCurrentDay(_ now: Binding<Date>) -> some View {
        let center = NotificationCenter.default
        return self
            .onReceive(center.publisher(for: .NSCalendarDayChanged).receive(on: DispatchQueue.main)) { _ in
                now.wrappedValue = Date()
            }
            .onReceive(center.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                now.wrappedValue = Date()
            }
            .onReceive(center.publisher(for: .NSSystemTimeZoneDidChange).receive(on: DispatchQueue.main)) { _ in
                now.wrappedValue = Date()
            }
            .onAppear { now.wrappedValue = Date() }
    }
}
