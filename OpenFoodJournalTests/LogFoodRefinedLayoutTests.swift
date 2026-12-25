import CoreGraphics
import Testing
@testable import OpenFoodJournal

@MainActor
struct LogFoodRefinedLayoutTests {
    @Test func headerMovesUpOnlyWithoutBarButtons() {
        // 62 pt is a typical sheet navigation bar inset.
        #expect(LogFoodArtworkLayout.headerTop(safeAreaTop: 62, showsBarButtons: false) == -26)
        #expect(LogFoodArtworkLayout.headerTop(safeAreaTop: 62, showsBarButtons: true) == 12)
        #expect(LogFoodArtworkLayout.headerTop(safeAreaTop: 0, showsBarButtons: false) == 12)
    }

    @Test func stepperCentersOnTheIllustration() {
        for height: CGFloat in [44, 70] {
            let center = LogFoodArtworkLayout.stepperTop(stepperHeight: height) + height / 2
            #expect(center == LogFoodArtworkLayout.expandedSide / 2)
        }
        #expect(LogFoodArtworkLayout.stepperTop(stepperHeight: 400) == 0)
        #expect((20...24).contains(LogFoodArtworkLayout.cardClearance))
    }
}
