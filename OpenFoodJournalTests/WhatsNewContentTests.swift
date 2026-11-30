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

    @Test("Background Assistant leads 1.6 and iPad support appears only on iPad",
          arguments: OFJBuildEnvironment.allCases)
    func deviceGate(environment: OFJBuildEnvironment) {
        let phone = WhatsNewContent.highlights(for: .v1_6, environment: environment, isPad: false).map(\.id)
        let pad = WhatsNewContent.highlights(for: .v1_6, environment: environment, isPad: true).map(\.id)
        #expect(phone.first == "background-assistant")
        #expect(!phone.contains("ipad"))
        #expect(Array(pad.prefix(2)) == ["background-assistant", "ipad"])
        #expect(phone.contains("saved-foods") && phone.contains("siri"))
    }

    @Test("Gated 1.6 highlights follow their build feature gates", arguments: OFJBuildEnvironment.allCases)
    func featureGates(environment: OFJBuildEnvironment) {
        let ids = Set(WhatsNewContent.highlights(for: .v1_6, environment: environment, isPad: false).map(\.id))
        #expect(ids.contains("scan-handoff") == AssistantScanHandoffFeature.isEnabled(in: environment))
        #expect(ids.contains("composer") == AssistantComposerMotionFeature.isEnabled(in: environment))
        #expect(ids.contains("saved-prompts") == AssistantSavedPromptsFeature.isEnabled(in: environment))
        #expect(ids.contains("nutrient-goals") == SettingsHubFeature.isEnabled(in: environment))
    }

    @Test("Only the background Assistant and iPad highlights are featured")
    func featuredCards() {
        let featured = WhatsNewContent.highlights(for: .v1_6, environment: .debug, isPad: true)
            .filter(\.isFeatured).map(\.id)
        #expect(featured == ["background-assistant", "ipad"])
        #expect(WhatsNewContent.highlights(for: .v1_5, isPad: true).allSatisfy { !$0.isFeatured })
    }

    @Test("Every highlight has a unique id and its custom SVG assets")
    func assets() {
        for release in WhatsNewRelease.allCases {
            let highlights = WhatsNewContent.highlights(for: release, environment: .debug, isPad: true)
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
