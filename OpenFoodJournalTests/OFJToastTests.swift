// OpenFoodJournal — Toast placement and lifecycle contracts.
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct OFJToastTests {
    @Test func defaultPlacementRespectsSceneSafeArea() throws {
        let layout = try #require(OFJToastLayout.resolve(
            bounds: CGRect(x: 0, y: 0, width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            anchor: nil
        ))
        #expect(layout.leading == 16)
        #expect(layout.width == 370)
        #expect(layout.bottom == 46)
    }

    @Test func anchoredPlacementUsesActualSheetBarNotSceneWidth() throws {
        let layout = try #require(OFJToastLayout.resolve(
            bounds: CGRect(x: 0, y: 0, width: 1024, height: 768),
            safeArea: .zero,
            anchor: CGRect(x: 242, y: 650, width: 540, height: 68)
        ))
        #expect(layout.leading == 258)
        #expect(layout.width == 508)
        #expect(layout.bottom == 130)
    }

    @Test func waitsForAnOffscreenOrUndersizedAnchor() {
        let bounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        #expect(OFJToastLayout.resolve(bounds: bounds, safeArea: .zero,
                                      anchor: CGRect(x: 0, y: 920, width: 402, height: 60)) == nil)
        #expect(OFJToastLayout.resolve(bounds: bounds, safeArea: .zero,
                                      anchor: CGRect(x: 0, y: 700, width: 20, height: 60)) == nil)
    }

    @Test func cancellationAndReplacementOnlyApplyToMatchingPresentation() {
        let center = OFJToastCenter()
        let anchor = UUID()
        let toast = OFJToast(icon: .systemName("info.circle"), title: "Sample", message: "Synthetic content")
        var reasons: [OFJToastEndReason] = []
        center.present(toast, placement: .above(anchor)) { reasons.append($0) }
        center.cancel(placement: .above(UUID()))
        #expect(reasons.isEmpty)
        center.present(toast, placement: .bottom) { reasons.append($0) }
        #expect(reasons == [.replaced])
        center.cancel(placement: .above(anchor))
        #expect(reasons == [.replaced])
        center.cancel(placement: .bottom)
        #expect(reasons == [.replaced, .cancelled])
    }
}
