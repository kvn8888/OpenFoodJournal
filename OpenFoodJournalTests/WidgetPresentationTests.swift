// AGPL-3.0 License

import Foundation
import SwiftUI
import Testing
@testable import OpenFoodJournal

@MainActor
struct WidgetPresentationTests {
    @Test func catalogHasTenDistinctWidgetsInRequestedFamilies() {
        let all = OFJWidgetDesign.allCases
        #expect(all.count == 10)
        #expect(Set(all.map(\.kind)).count == 10)
        #expect(all.filter { $0.footprint == .large }.count == 3)
        #expect(all.filter { $0.footprint == .medium }.count == 5)
        #expect(all.filter { $0.footprint == .small }.count == 2)
        #expect(Set(all.map(\.name)).count == all.count)
        #expect(Set(all.map(\.primaryDestination)).isSubset(of: Set(OFJWidgetDestination.allCases)))
    }

    @Test func onlyExactLaneLocalReadOnlyLinksAreAccepted() throws {
        for destination in OFJWidgetDestination.allCases {
            #expect(OFJWidgetDestination.parse(destination.url) == destination)
        }
        let root = "\(OFJWidgetDestination.scheme)://open"
        for malformed in [
            "\(root)/journal?log=anything", "\(root)/journal#another",
            "\(root)/journal/extra", "\(root)/", "\(root)/scan",
            "\(root)/%6Aournal", "\(OFJWidgetDestination.scheme)://other/journal",
            "\(OFJWidgetDestination.scheme)://x@open/journal",
            "ofj-preview-widget://open/journal", "ofj-widget://open/journal",
            "https://open/journal"
        ] {
            let url = try #require(URL(string: malformed))
            #expect(OFJWidgetDestination.parse(url) == nil)
        }
        #expect(OFJWidgetDestination.scheme == "ofj-dev-widget")
        #expect(OFJWidgetDestination.parse(URL(string: "ofj-preview-widget://open/history")!,
                                          scheme: "ofj-preview-widget") == .history)
    }

    @Test func timelineUsesLocalCalendarAndRolloverAcrossDaylightSaving() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.firstWeekday = 2
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 14)))
        let week = OFJWidgetCalendar.week(containing: now, calendar: calendar)
        #expect(week.count == 7)
        #expect(calendar.component(.weekday, from: week[0]) == 2)
        #expect(week.contains { calendar.isDate($0, inSameDayAs: now) })
        let dates = OFJWidgetCalendar.timelineDates(from: now, calendar: calendar)
        #expect(dates.first == now)
        #expect(dates.count == 8)
        #expect(dates.dropFirst().allSatisfy { calendar.component(.hour, from: $0) == 0 })
        #expect(dates[2].timeIntervalSince(dates[1]) == 23 * 3600)
    }
}
