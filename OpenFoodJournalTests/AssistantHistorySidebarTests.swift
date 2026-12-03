// OpenFoodJournal — Assistant history sidebar, day header and send-time peek tests
// AGPL-3.0 License

import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantHistorySidebarTests {
    private func calendar(_ zone: String = "America/Los_Angeles", locale: String = "en_US") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        calendar.locale = Locale(identifier: locale)
        return calendar
    }

    private func date(_ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// Collapses the narrow no-break spaces some locales put before AM/PM.
    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    @Test("The conversation column follows the shape and usable width of the window")
    func conversationColumn() {
        for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390), .zero] {
            #expect(!OFJTabletMetrics.usesColumnHistory(in: size))
        }
        for size in [CGSize(width: 466, height: 678), CGSize(width: 890, height: 626),
                     CGSize(width: 626, height: 890), CGSize(width: 1024, height: 1366)] {
            #expect(OFJTabletMetrics.usesColumnHistory(in: size))
        }
        #expect(OFJTabletMetrics.assistantColumnWidth(availableWidth: 466) == 0)
        #expect(OFJTabletMetrics.assistantColumnWidth(availableWidth: 600) == 200)
        #expect(OFJTabletMetrics.assistantColumnWidth(availableWidth: 1024) == 300)
    }

    // MARK: Feature gate

    @Test("history sidebar is available in all builds")
    func featureGate() {
        #expect(AssistantHistoryFeature.isEnabled(in: .debug))
        #expect(AssistantHistoryFeature.isEnabled(in: .preview))
        #expect(AssistantHistoryFeature.isEnabled(in: .release))
    }

    // MARK: Day headers

    @Test("a thread that lives entirely in today has no day headers")
    func todayOnlyThreadHasNoHeaders() {
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 18)
        let rows = (0..<4).map { (id: UUID(), date: date(cal, 2026, 11, 29, 9 + $0)) }
        #expect(AssistantTranscriptDates.headers(for: rows, now: now, calendar: cal).isEmpty)
        #expect(AssistantTranscriptDates.headers(for: [], now: now, calendar: cal).isEmpty)
    }

    @Test("crossing midnight shows exactly one header per day, on the first row of each")
    func midnightCrossing() {
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 9)
        let rows = [
            (id: UUID(), date: date(cal, 2026, 11, 28, 23, 52)),
            (id: UUID(), date: date(cal, 2026, 11, 28, 23, 53)),
            (id: UUID(), date: date(cal, 2026, 11, 29, 0, 6)),
            (id: UUID(), date: date(cal, 2026, 11, 29, 0, 7)),
        ]
        let headers = AssistantTranscriptDates.headers(for: rows, now: now, calendar: cal)
        #expect(headers.count == 2)
        #expect(headers[rows[0].id] == cal.startOfDay(for: rows[0].date))
        #expect(headers[rows[2].id] == cal.startOfDay(for: rows[2].date))
        #expect(headers[rows[1].id] == nil)
        #expect(headers[rows[3].id] == nil)
    }

    @Test("a thread from yesterday opened today still shows its historical day header")
    func historicalThreadOpenedNextDay() {
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 8)
        let rows = (0..<3).map { (id: UUID(), date: date(cal, 2026, 11, 28, 14, $0)) }
        let headers = AssistantTranscriptDates.headers(for: rows, now: now, calendar: cal)
        #expect(headers.count == 1)
        #expect(headers[rows[0].id] != nil)
    }

    @Test("out-of-order timestamps never repeat or reopen a day")
    func outOfOrderTimestamps() {
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 8)
        let rows = [
            (id: UUID(), date: date(cal, 2026, 11, 26, 10)),
            (id: UUID(), date: date(cal, 2026, 11, 27, 10)),
            (id: UUID(), date: date(cal, 2026, 11, 26, 11)), // merged late, earlier day
            (id: UUID(), date: date(cal, 2026, 11, 27, 12)),
            (id: UUID(), date: date(cal, 2026, 11, 28, 9)),
        ]
        let headers = AssistantTranscriptDates.headers(for: rows, now: now, calendar: cal)
        #expect(headers.count == 3)
        #expect(Set(headers.values).count == 3)
        #expect(headers[rows[2].id] == nil)
        #expect(headers[rows[3].id] == nil)
        // Header days ascend in transcript order.
        let ordered = rows.compactMap { headers[$0.id] }
        #expect(ordered == ordered.sorted())
    }

    @Test("day boundaries follow the device time zone, not UTC")
    func timeZoneBoundaries() {
        let pacific = calendar("America/Los_Angeles")
        let tokyo = calendar("Asia/Tokyo")
        // 2026-11-29 06:30 UTC: Nov 28 22:30 in Los Angeles, Nov 29 15:30 in Tokyo.
        let instant = Date(timeIntervalSince1970: 1_795_933_800)
        let later = instant.addingTimeInterval(3 * 3600) // Nov 29 01:30 LA, Nov 29 18:30 Tokyo
        let rows = [(id: UUID(), date: instant), (id: UUID(), date: later)]

        let pacificHeaders = AssistantTranscriptDates.headers(for: rows, now: later, calendar: pacific)
        #expect(pacificHeaders.count == 2)

        let tokyoHeaders = AssistantTranscriptDates.headers(for: rows, now: later, calendar: tokyo)
        #expect(tokyoHeaders.isEmpty) // both today in Tokyo
    }

    @Test("header titles: relative days, weekday within a week, then month and day")
    func headerTitles() {
        let cal = calendar()
        let locale = Locale(identifier: "en_US")
        let now = date(cal, 2026, 11, 29, 10) // Sunday
        func title(_ day: Date) -> String {
            AssistantTranscriptDates.headerTitle(for: day, now: now, calendar: cal, locale: locale)
        }
        #expect(title(date(cal, 2026, 11, 29, 1)) == "Today")
        #expect(title(date(cal, 2026, 11, 28, 23)) == "Yesterday")
        #expect(title(date(cal, 2026, 11, 25)) == "Wednesday")
        let sameYear = title(date(cal, 2026, 11, 3))
        #expect(sameYear.contains("Nov") && sameYear.contains("3") && !sameYear.contains("2026"))
        let lastYear = title(date(cal, 2025, 12, 24))
        #expect(lastYear.contains("Dec") && lastYear.contains("24") && lastYear.contains("2025"))

        // Localized relative day names.
        let french = AssistantTranscriptDates.headerTitle(
            for: date(cal, 2026, 11, 28), now: now, calendar: cal, locale: Locale(identifier: "fr_FR")
        )
        #expect(french.lowercased() == "hier")
    }

    @Test("relative headings use the injected calendar day rather than the wall clock")
    func relativeHeadingsUseInjectedReference() {
        let cal = calendar("America/Los_Angeles")
        let english = Locale(identifier: "en_US")
        let french = Locale(identifier: "fr_FR")
        // Use dates far from the runner's actual clock and around DST. The
        // yesterday timestamp is only minutes older, but a different local day.
        let references = [
            date(cal, 2000, 1, 2, 0, 5),
            date(cal, 2026, 3, 9, 0, 5),
            date(cal, 2037, 11, 2, 0, 5),
        ]
        for now in references {
            let yesterday = now.addingTimeInterval(-10 * 60)
            #expect(AssistantTranscriptDates.headerTitle(for: now, now: now, calendar: cal, locale: english) == "Today")
            #expect(AssistantTranscriptDates.headerTitle(for: yesterday, now: now, calendar: cal, locale: english) == "Yesterday")
            #expect(AssistantSidebarSections.title(for: .today, now: now, calendar: cal, locale: english) == "Today")
            #expect(AssistantSidebarSections.title(for: .yesterday, now: now, calendar: cal, locale: english) == "Yesterday")
            let frenchHeader = AssistantTranscriptDates.headerTitle(for: yesterday, now: now, calendar: cal, locale: french)
            let frenchSection = AssistantSidebarSections.title(for: .yesterday, now: now, calendar: cal, locale: french)
            #expect(frenchHeader.lowercased() == "hier")
            #expect(frenchSection == frenchHeader)
        }
    }

    @Test("send times follow the locale's clock")
    func timeLabels() {
        let cal = calendar()
        let evening = date(cal, 2026, 11, 29, 21, 41)
        let us = normalized(AssistantTranscriptDates.timeLabel(for: evening, calendar: cal, locale: Locale(identifier: "en_US")))
        #expect(us == "9:41 PM")
        let german = AssistantTranscriptDates.timeLabel(for: evening, calendar: cal, locale: Locale(identifier: "de_DE"))
        #expect(german == "21:41")
        let spoken = AssistantTranscriptDates.accessibilityLabel(for: evening, calendar: cal, locale: Locale(identifier: "en_US"))
        #expect(spoken.contains("Sunday") && spoken.contains("November") && spoken.contains("29"))
    }

    // MARK: Send-time peek

    @Test("peek tracks the finger, then rubber-bands past the time column")
    func peekRubberBand() {
        #expect(AssistantTimestampPeek.reveal(forDrag: -40) == 0)
        #expect(AssistantTimestampPeek.reveal(forDrag: .nan) == 0)
        #expect(AssistantTimestampPeek.reveal(forDrag: 30) == 30)
        #expect(AssistantTimestampPeek.reveal(forDrag: 52) == 52)
        let far = AssistantTimestampPeek.reveal(forDrag: 400)
        #expect(far > 52 && far < 52 + 18)
        // The widest user bubble (40 pt spacer + 16 pt margin) stays on screen.
        #expect(AssistantTimestampPeek.revealDistance <= 40 + 16)
        #expect(AssistantTimestampPeek.reveal(forDrag: 120) < AssistantTimestampPeek.reveal(forDrag: 200))
        #expect(AssistantTimestampPeek.timeOpacity(0) == 0)
        #expect(AssistantTimestampPeek.timeOpacity(52) == 1)
    }

    // MARK: Gesture arbitration

    @Test("direction separates the sidebar from the send-time peek")
    func gestureResolution() {
        // Toward trailing opens the sidebar from the edge or the transcript.
        #expect(AssistantTranscriptGesture.resolve(towardTrailing: true, leadingInset: 4, timestampsAvailable: true) == .sidebar)
        #expect(AssistantTranscriptGesture.resolve(towardTrailing: true, leadingInset: 200, timestampsAvailable: true) == .sidebar)
        // Toward leading inside the transcript peeks at times.
        #expect(AssistantTranscriptGesture.resolve(towardTrailing: false, leadingInset: 200, timestampsAvailable: true) == .timestamps)
        // Not from the edge strip, and not on an empty thread.
        #expect(AssistantTranscriptGesture.resolve(towardTrailing: false, leadingInset: 10, timestampsAvailable: true) == nil)
        #expect(AssistantTranscriptGesture.resolve(towardTrailing: false, leadingInset: 200, timestampsAvailable: false) == nil)
    }

    // MARK: Sidebar motion

    @Test("progress follows the finger and clamps")
    func sidebarProgress() {
        let travel = AssistantSidebarMotion.travel(forWidth: 402)
        #expect(travel > 180 && travel <= 320)
        #expect(AssistantSidebarMotion.progress(from: 0, translation: travel / 2, travel: travel) == 0.5)
        #expect(AssistantSidebarMotion.progress(from: 0, translation: -50, travel: travel) == 0)
        #expect(AssistantSidebarMotion.progress(from: 1, translation: 80, travel: travel) == 1)
        #expect(AssistantSidebarMotion.progress(from: 1, translation: -travel, travel: travel) == 0)
    }

    @Test("release: flicks decide, slow releases project, reversal cancels")
    func sidebarRelease() {
        let travel: CGFloat = 280
        // A short fast flick opens; a fast reverse flick closes.
        #expect(AssistantSidebarMotion.settlesOpen(progress: 0.15, velocity: 900, travel: travel))
        #expect(!AssistantSidebarMotion.settlesOpen(progress: 0.85, velocity: -900, travel: travel))
        // Slow releases settle to the nearer side.
        #expect(AssistantSidebarMotion.settlesOpen(progress: 0.62, velocity: 0, travel: travel))
        #expect(!AssistantSidebarMotion.settlesOpen(progress: 0.38, velocity: 0, travel: travel))
        // Dragged most of the way, then reversed before letting go: cancels.
        #expect(!AssistantSidebarMotion.settlesOpen(progress: 0.55, velocity: -400, travel: travel))
    }

    @Test("release spring continues the finger's velocity")
    func sidebarInitialVelocity() {
        let toward = AssistantSidebarMotion.initialVelocity(progress: 0.5, target: 1, velocity: 560, travel: 280)
        #expect(abs(toward - 4) < 0.001) // 2 progress/s over 0.5 remaining
        let away = AssistantSidebarMotion.initialVelocity(progress: 0.5, target: 1, velocity: -280, travel: 280)
        #expect(away < 0)
        #expect(AssistantSidebarMotion.initialVelocity(progress: 1, target: 1, velocity: 500, travel: 280) == 0)
        #expect(AssistantSidebarMotion.initialVelocity(progress: 0.99, target: 1, velocity: 9_000, travel: 280) == 14)
    }

    @Test("visual mapping: chat fades to a ghost, content arrives from a blur")
    func sidebarVisuals() {
        #expect(AssistantSidebarMotion.chatBlur(0) == 0)
        #expect(AssistantSidebarMotion.chatOpacity(0) == 1)
        #expect(AssistantSidebarMotion.chatOpacity(1) > 0.2 && AssistantSidebarMotion.chatOpacity(1) < 0.3)
        #expect(AssistantSidebarMotion.contentOpacity(0) == 0)
        #expect(AssistantSidebarMotion.contentOpacity(1) == 1)
        #expect(AssistantSidebarMotion.contentOffset(0, reduceMotion: false) < 0)
        #expect(AssistantSidebarMotion.contentOffset(1, reduceMotion: false) == 0)
        #expect(AssistantSidebarMotion.contentOffset(0, reduceMotion: true) == 0)
        #expect(AssistantSidebarMotion.contentBlur(0, reduceMotion: true) == 0)
        #expect(AssistantSidebarMotion.barProgress(0.3) == 0)
        #expect(AssistantSidebarMotion.barProgress(1) == 1)
    }

    // MARK: Sections and search

    @Test("threads group into recency sections in order")
    func sections() {
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 10)
        let input: [(id: UUID, updatedAt: Date)] = [
            (UUID(), date(cal, 2026, 11, 29, 12)), // future skew → today
            (UUID(), date(cal, 2026, 11, 29, 8)),
            (UUID(), date(cal, 2026, 11, 28, 23)),
            (UUID(), date(cal, 2026, 11, 26)),
            (UUID(), date(cal, 2026, 11, 17)),
            (UUID(), date(cal, 2026, 10, 14)),
            (UUID(), date(cal, 2025, 12, 2)),
        ]
        let sections = AssistantSidebarSections.group(input, now: now, calendar: cal)
        #expect(sections.map(\.ids.count) == [2, 1, 1, 1, 1, 1])
        #expect(sections[0].bucket == .today)
        #expect(sections[1].bucket == .yesterday)
        #expect(sections[2].bucket == .previousWeek)
        #expect(sections[3].bucket == .previousMonth)

        let locale = Locale(identifier: "en_US")
        #expect(AssistantSidebarSections.title(for: .today, now: now, calendar: cal, locale: locale) == "Today")
        #expect(AssistantSidebarSections.title(for: .yesterday, now: now, calendar: cal, locale: locale) == "Yesterday")
        #expect(AssistantSidebarSections.title(for: sections[4].bucket, now: now, calendar: cal, locale: locale) == "October")
        #expect(AssistantSidebarSections.title(for: sections[5].bucket, now: now, calendar: cal, locale: locale) == "December 2025")
    }

    @Test("search matches titles and messages, ignoring case and accents")
    func search() {
        #expect(AssistantSidebarSections.match(query: "  ", title: "Anything", messages: []).matches)
        let title = AssistantSidebarSections.match(query: "protein", title: "Protein goal planning", messages: [])
        #expect(title.matches && title.snippet == nil)
        let body = AssistantSidebarSections.match(
            query: "creme",
            title: "Dessert",
            messages: ["A long opening line about dinner plans before the important part: crème brûlée has about 300 kcal per ramekin, which is quite a lot."]
        )
        #expect(body.matches)
        #expect(body.snippet?.contains("crème") == true)
        #expect(body.snippet?.hasPrefix("…") == true)
        #expect(!AssistantSidebarSections.match(query: "sodium", title: "Dessert", messages: ["sugar"]).matches)
    }

    // MARK: Fixture

    @Test("history fixture spans sections and crosses midnight")
    func historyFixture() throws {
        let container = try ModelContainer(
            for: ChatThread.self, ChatMessage.self, ChatAttachment.self, ChatContextCheckpoint.self,
            ChatSourceArtifact.self, ChatAgentRun.self, ChatWriteExecutionRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = container.mainContext
        let cal = calendar()
        let now = date(cal, 2026, 11, 29, 15)
        let first = AssistantComposerDemo.historyThreads(in: context, now: now, calendar: cal)
        #expect(first.title == "Late-night snack check")

        let rows = first.safeMessages.map { (id: $0.id, date: $0.timestamp) }
        #expect(AssistantTranscriptDates.headers(for: rows, now: now, calendar: cal).count == 2)

        let threads = try context.fetch(FetchDescriptor<ChatThread>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
        let sections = AssistantSidebarSections.group(threads.map { ($0.id, $0.updatedAt) }, now: now, calendar: cal)
        #expect(sections.count >= 4)
        #expect(sections.first?.bucket == .today)
    }
}
