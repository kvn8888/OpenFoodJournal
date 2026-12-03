import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct LogFoodHeaderMotionTests {
    @Test func restKeepsLargeTitleArtAndControls() {
        #expect(LogFoodHeaderMotion.titleProgress(offset: 0) == 0)
        #expect(LogFoodHeaderMotion.artScale(offset: 0, artHeight: 156) == 1)
        #expect(LogFoodHeaderMotion.controlsOpacity(offset: 0) == 1)
        #expect(LogFoodHeaderMotion.controlsOffset(offset: 0) == 0)
    }

    @Test func editorScrollingPreservesTheLoggingToolbarUntilTheReturnFinishes() {
        let scroll = LogFoodHeaderScrollState()
        scroll.update(offset: 80)
        scroll.update(offset: 0, updatesLoggingTitle: false)
        #expect(scroll.offset == 0)
        #expect(scroll.showsToolbarIdentity)
        scroll.update(offset: 0)
        #expect(!scroll.showsToolbarIdentity)
    }

    @Test func scrollingUpCrossfadesWithoutStretching() {
        #expect(LogFoodHeaderMotion.titleProgress(offset: 32) == 0.5)
        #expect(LogFoodHeaderMotion.titleProgress(offset: 100) == 1)
        #expect(LogFoodHeaderMotion.artScale(offset: 100, artHeight: 156) == 1)
        #expect(LogFoodHeaderMotion.controlsOffset(offset: 100) == 0)
        #expect(LogFoodHeaderMotion.controlsOpacity(offset: 20) == 0.5)
        #expect(LogFoodHeaderMotion.controlsOpacity(offset: 40) == 0)
    }

    @Test func overscrollStretchesArtFromTopAndMovesControlsHalfThePull() {
        #expect(LogFoodHeaderMotion.titleProgress(offset: -110) == 0)
        let scale = LogFoodHeaderMotion.artScale(offset: -110, artHeight: 156)
        #expect(abs(scale - (1 + 88.0 / 156)) < 0.0001)
        #expect(LogFoodHeaderMotion.controlsOffset(offset: -110) == 55)
        #expect(LogFoodHeaderMotion.controlsOpacity(offset: -110) == 1)
        #expect(LogFoodHeaderMotion.artScale(offset: -110, artHeight: 0) == 1)
    }
}
