// OpenFoodJournal — Assistant composer motion state & softness curve tests
// AGPL-3.0 License

import Foundation
import SwiftUI
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantComposerMotionTests {
    // MARK: Surface geometry continuity

    @Test("composer rests compact and expands continuously on focus, text, attachments, or editing")
    func surfaceModeTransitions() {
        var state = AssistantComposerState()
        #expect(state.surfaceMode == .compact)
        #expect(state.composerCornerRadius == OFJLayout.assistantComposerRestingHeight / 2)

        // Focus expands
        state.updateFocus(true)
        #expect(state.surfaceMode == .expanded)
        #expect(state.composerCornerRadius == OFJRadius.card)

        // Unfocus without content restores compact pill
        state.updateFocus(false)
        #expect(state.surfaceMode == .compact)

        // Staged attachments keep composer expanded even when unfocused
        state.updateAttachments(count: 2, hasScanSuggestions: true)
        #expect(state.surfaceMode == .expanded)
        #expect(state.showsScanSuggestionTray)

        // Removing all attachments contracts back to compact
        state.updateAttachments(count: 0, hasScanSuggestions: false)
        #expect(state.surfaceMode == .compact)
        #expect(!state.showsScanSuggestionTray)
    }

    // MARK: Anchored overlays, rapid reversal, and interruption

    @Test("anchored overlays toggle cleanly, switch without orphan state, and lock out during streaming")
    func overlayTogglingAndStreamingLockout() {
        var state = AssistantComposerState()
        #expect(state.overlay == .none)
        #expect(!state.showsProgressiveSoftness)
        #expect(state.attachmentTriggerRotationDegrees == 0)

        // Open attachments
        state.toggleOverlay(.attachments)
        #expect(state.overlay == .attachments)
        #expect(state.showsProgressiveSoftness)
        #expect(state.attachmentTriggerRotationDegrees == 45)

        // Switch directly to model mode without getting stuck
        state.toggleOverlay(.modelMode)
        #expect(state.overlay == .modelMode)
        #expect(state.isModelModeOverlayOpen)
        #expect(state.attachmentTriggerRotationDegrees == 0)

        // Rapid reversal closes back to .none
        state.toggleOverlay(.modelMode)
        #expect(state.overlay == .none)
        #expect(!state.showsProgressiveSoftness)

        // Streaming dismisses any active overlay and blocks opening new ones
        state.toggleOverlay(.attachments)
        state.updateStreaming(true)
        #expect(state.overlay == .none)
        state.toggleOverlay(.modelMode)
        #expect(state.overlay == .none)
    }

    @Test("text-only composer bypasses gated overlays without altering draft focus")
    func textOnlyCapabilities() {
        let capabilities = AssistantComposerCapabilities.textOnly
        var state = AssistantComposerState(isFocused: true, hasDraftText: true)
        #expect(!capabilities.attachments)
        #expect(!capabilities.modelSelection)
        #expect(!capabilities.savedPrompts)
        #expect(!capabilities.persistentContext)
        for overlay in [AssistantComposerOverlay.attachments, .modelMode] {
            state.toggleOverlay(overlay, capabilities: capabilities)
            #expect(state.overlay == .none)
            #expect(state.hasDraftText)
            #expect(state.isFocused)
        }
        state.toggleOverlay(.attachments, capabilities: .regular)
        #expect(state.overlay == .attachments)
        state.toggleOverlay(.modelMode, capabilities: capabilities)
        #expect(state.overlay == .none)
    }

    // MARK: Focus & keyboard coordination

    @Test("opening overlays and removing attachments never accidentally drop focus")
    func focusPreservationAcrossComposerControls() {
        var state = AssistantComposerState(
            isFocused: true,
            hasDraftText: true,
            attachmentCount: 2,
            hasScanSuggestions: true
        )

        // Opening and closing attachment surface while focused preserves focus
        state.toggleOverlay(.attachments)
        #expect(state.isFocused)
        #expect(state.softensUnderlyingAttachments)

        state.dismissOverlay()
        #expect(state.isFocused)
        #expect(!state.softensUnderlyingAttachments)

        // Removing all attachments while focused contracts content without dismissing keyboard
        state.updateAttachments(count: 0, hasScanSuggestions: false)
        #expect(state.isFocused)
        #expect(state.hasDraftText)
    }

    @Test("auxiliary trays and empty-state starters coordinate with focus and overlays")
    func auxiliaryVisibilityChoreography() {
        var state = AssistantComposerState()
        #expect(state.showsEmptyStateStarters)

        // Focus hides empty-state starters; unfocus brings them back
        state.updateFocus(true)
        #expect(!state.showsEmptyStateStarters)
        state.updateFocus(false)
        #expect(state.showsEmptyStateStarters)

        // Open overlay hides empty-state starters; dismiss restores them
        state.toggleOverlay(.attachments)
        #expect(!state.showsEmptyStateStarters)
        state.dismissOverlay()
        #expect(state.showsEmptyStateStarters)

        // Staged scan photos show scan suggestions when unfocused and blank draft
        state.updateAttachments(count: 1, hasScanSuggestions: true)
        #expect(state.showsScanSuggestionTray)

        // Focusing hides scan suggestions; unfocusing restores them
        state.updateFocus(true)
        #expect(!state.showsScanSuggestionTray)
        state.updateFocus(false)
        #expect(state.showsScanSuggestionTray)

        // Typing draft text suppresses scan suggestions even after unfocusing
        state.updateDraftText("Log this for lunch")
        #expect(!state.showsScanSuggestionTray)
    }

    @Test("editing lifecycle and context resets converge cleanly")
    func editingAndContextResets() {
        var state = AssistantComposerState()
        state.toggleOverlay(.attachments)

        state.beginEditing(hasDraftText: true, attachmentCount: 1)
        #expect(state.isEditing)
        #expect(state.isFocused)
        #expect(state.overlay == .none)
        #expect(state.surfaceMode == .expanded)

        state.cancelEditing()
        #expect(!state.isEditing)
        #expect(!state.isFocused)
        #expect(!state.hasDraftText)
        #expect(state.attachmentCount == 0)
        #expect(state.surfaceMode == .compact)

        state.toggleOverlay(.modelMode)
        state.handleContextReset()
        #expect(state.overlay == .none)
    }

    // MARK: Progressive softness curve

    @Test("progressive softness is monotonic in space and scales linearly with presentation progress")
    func progressiveSoftnessFalloff() {
        // Boundary conditions
        #expect(OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0, progress: 1) == 1)
        #expect(OFJProgressiveSoftnessCurve.weight(normalizedDistance: 1, progress: 1) == 0)
        #expect(OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0, progress: 0) == 0)

        // Monotonic decrease as distance from the overlay edge grows (lower -> middle -> upper)
        let lower = OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0.15, progress: 1)
        let middle = OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0.50, progress: 1)
        let upper = OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0.85, progress: 1)
        #expect(lower > middle)
        #expect(middle > upper)
        #expect(upper > 0)

        // Temporal scaling
        let halfProgress = OFJProgressiveSoftnessCurve.weight(normalizedDistance: 0.50, progress: 0.5)
        #expect(abs(halfProgress - (middle * 0.5)) < 0.0001)

        // Out-of-bounds clamping
        #expect(OFJProgressiveSoftnessCurve.weight(normalizedDistance: -1, progress: 2) == 1)
        #expect(OFJProgressiveSoftnessCurve.weight(normalizedDistance: 2, progress: -1) == 0)

        // Multi-stop feathered gradient stays ordered from top (0) to bottom (1)
        let stops = OFJProgressiveSoftnessCurve.maskStops(progress: 1, maxOpacity: 0.8, sampleCount: 7)
        #expect(stops.count == 7)
        #expect(stops.first?.location == 0)
        #expect(stops.last?.location == 1)
    }

    @Test("Reduce Motion removes spring geometry animation while preserving quick opacity choreography")
    func reduceMotionTokens() {
        #expect(OFJMotion.resolved(OFJMotion.composerSurfaceSpring, reduceMotion: false) != nil)
        #expect(OFJMotion.resolved(OFJMotion.composerSurfaceSpring, reduceMotion: true) == nil)
        #expect(OFJMotion.resolved(OFJMotion.anchoredPanelSpring, reduceMotion: true) == nil)
    }
}
