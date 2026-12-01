// AGPL-3.0 License

import Foundation
import Observation

@MainActor
@Observable
final class AppNavigationRouter {
    struct AssistantHandoff: Equatable {
        let id = UUID()
        let prompt: String
    }

    private(set) var pendingAssistantHandoff: AssistantHandoff?

    /// Scan photos waiting for the Assistant composer. Kept separate from the
    /// text handoff on purpose: Siri prompts auto-submit, scan photos never do.
    private(set) var pendingAssistantPhotoHandoff: AssistantPhotoHandoff?
    private(set) var assistantRemainingImageSlots = AssistantPhotoHandoff.maximumImages

    /// Shared-element transition state for scan → composer handoffs. Lives on
    /// the router because both ends (the scan sheet and the Assistant tab)
    /// already receive the router through the environment.
    let attachmentTransition = AssistantAttachmentTransitionCoordinator()

    func openAssistant(with prompt: String) {
        pendingAssistantHandoff = AssistantHandoff(prompt: prompt)
    }

    func takeAssistantPrompt() -> String? {
        let prompt = pendingAssistantHandoff?.prompt
        pendingAssistantHandoff = nil
        return prompt
    }

    /// Stages an entire scan photo batch for the composer; the remaining
    /// slots include images already in its draft and any reserved import.
    @discardableResult
    func openAssistant(
        withPhotos handoff: AssistantPhotoHandoff,
        environment: OFJBuildEnvironment? = nil
    ) -> Bool {
        guard AssistantScanHandoffFeature.isEnabled(in: environment ?? .current),
              !handoff.attachments.isEmpty,
              handoff.attachments.allSatisfy(\.isImage),
              pendingAssistantPhotoHandoff == nil,
              handoff.attachments.count <= assistantRemainingImageSlots
        else { return false }
        pendingAssistantPhotoHandoff = handoff
        return true
    }

    func updateAssistantImageSlots(_ remaining: Int) {
        assistantRemainingImageSlots = min(AssistantPhotoHandoff.maximumImages, max(0, remaining))
    }

    /// Consume only when every new image fits the *current* draft. The
    /// published capacity used by the scan sheet may be stale. A rejection
    /// retains the entire pending batch and its identities for a later retry.
    func takeAssistantPhotoHandoff(
        into existing: [ChatDraftAttachment]
    ) -> (handoff: AssistantPhotoHandoff, merge: AssistantComposerMergeResult)? {
        guard let handoff = pendingAssistantPhotoHandoff else { return nil }
        let merge = AssistantComposerHandoffReducer.merge(
            handoff.attachments,
            into: existing,
            maximumImages: AssistantPhotoHandoff.maximumImages
        )
        guard merge.droppedCount == 0 else { return nil }
        pendingAssistantPhotoHandoff = nil
        return (handoff, merge)
    }

    /// Only an explicit user decision can discard a blocked scan batch.
    func discardAssistantPhotoHandoff(id: UUID) {
        guard pendingAssistantPhotoHandoff?.id == id else { return }
        pendingAssistantPhotoHandoff = nil
        attachmentTransition.cancel()
    }
}
