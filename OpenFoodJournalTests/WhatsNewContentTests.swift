// OpenFoodJournal — What's New content tests
// AGPL-3.0 License

import Foundation
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct WhatsNewContentTests {
    @Test("1.6 is the default tab and 1.5 stays available")
    func releases() {
        #expect(WhatsNewRelease.current == .v1_6)
        #expect(WhatsNewRelease.allCases.map(\.rawValue) == ["1.6", "1.5"])
    }

    @Test("Background Assistant leads 1.6 and iPad support appears only on iPad")
    func deviceGate() {
        let phone = WhatsNewContent.highlights(for: .v1_6, isPad: false).map(\.id)
        let pad = WhatsNewContent.highlights(for: .v1_6, isPad: true).map(\.id)
        #expect(phone.first == "background-assistant")
        #expect(!phone.contains("ipad"))
        #expect(Array(pad.prefix(2)) == ["background-assistant", "ipad"])
        #expect(phone.contains("saved-foods") && phone.contains("siri"))
    }

    @Test("Every build lists the shipped 1.6 highlights")
    func shippedHighlights() {
        let ids = Set(WhatsNewContent.highlights(for: .v1_6, isPad: false).map(\.id))
        #expect(ids.isSuperset(of: ["scan-handoff", "composer", "saved-prompts", "nutrient-goals"]))
    }

    @Test("Only the background Assistant and iPad highlights are featured")
    func featuredCards() {
        let featured = WhatsNewContent.highlights(for: .v1_6, isPad: true)
            .filter(\.isFeatured).map(\.id)
        #expect(featured == ["background-assistant", "ipad"])
        #expect(WhatsNewContent.highlights(for: .v1_5, isPad: true).allSatisfy { !$0.isFeatured })
    }

    @Test("Every highlight has a unique id and its custom SVG assets")
    func assets() {
        for release in WhatsNewRelease.allCases {
            let highlights = WhatsNewContent.highlights(for: release, isPad: true)
            #expect(Set(highlights.map(\.id)).count == highlights.count)
            for highlight in highlights {
                #expect(UIImage(named: highlight.symbol) != nil, "Missing asset \(highlight.symbol)")
                if let illustration = highlight.illustration {
                    #expect(UIImage(named: illustration) != nil, "Missing asset \(illustration)")
                }
            }
        }
    }
}
