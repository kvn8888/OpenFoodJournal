// AGPL-3.0 License

import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import OpenFoodJournal

/// Hosted simulator only. Renders the actual shared widget view, not a mock of
/// it. Attachments are content previews, not SpringBoard system screenshots.
final class WidgetGalleryArtifactTests: XCTestCase {
    @MainActor
    func testRenderAllWidgetDesigns() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.firstWeekday = 1
        var images = Set<Data>()
        for design in OFJWidgetDesign.allCases {
            for (appearance, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
                let size = design.footprint.gallerySize
                let view = OFJWidgetPresentation(design: design, date: OFJWidgetCalendar.galleryDate, linksEnabled: false)
                    .background { OFJWidgetBackground(design: design) }
                    .frame(width: size.width, height: size.height)
                    .clipShape(.rect(cornerRadius: 26))
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.calendar, calendar)
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.dynamicTypeSize, .large)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                let bitmap = try XCTUnwrap(image.cgImage)
                XCTAssertEqual(bitmap.width, Int(size.width * 3))
                XCTAssertEqual(bitmap.height, Int(size.height * 3))
                let data = try XCTUnwrap(image.pngData())
                XCTAssertTrue(images.insert(data).inserted, "Duplicate widget preview: \(design.id) \(appearance)")
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
                attachment.name = "widget--\(design.id)--\(appearance)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        // Ten data-layout examples, deliberately labeled SAMPLE DATA by the
        // identical shared presentation. No app store or group is opened.
        let snapshot = OFJWidgetDataSnapshot.artworkFixture(calendar: calendar)
        XCTAssertTrue(snapshot.isValid(calendar: calendar))
        for design in OFJWidgetDataArtworkCase.allCases {
            for (appearance, scheme) in [("light", ColorScheme.light), ("dark", ColorScheme.dark)] {
                let size = design.footprint.gallerySize
                let view = OFJWidgetDataPresentation(footprint: design.footprint, state: .fresh(snapshot),
                                                     selection: design.selection, artwork: true)
                    .background { OFJWidgetDataBackground() }
                    .frame(width: size.width, height: size.height)
                    .clipShape(.rect(cornerRadius: 26))
                    .environment(\.colorScheme, scheme)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.calendar, calendar)
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.dynamicTypeSize, .large)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 3
                let image = try XCTUnwrap(renderer.uiImage)
                let bitmap = try XCTUnwrap(image.cgImage)
                XCTAssertEqual(bitmap.width, Int(size.width * 3))
                XCTAssertEqual(bitmap.height, Int(size.height * 3))
                let data = try XCTUnwrap(image.pngData())
                XCTAssertTrue(images.insert(data).inserted, "Duplicate data widget preview: \(design.id) \(appearance)")
                let attachment = XCTAttachment(data: data, uniformTypeIdentifier: "public.png")
                attachment.name = "widget--data\(design.id.prefix(1).uppercased())\(design.id.dropFirst())--\(appearance)"
                attachment.lifetime = .keepAlways
                add(attachment)
            }
        }
        XCTAssertEqual(images.count, 40)
    }
}
