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

    /// Stages scan photos for the composer. Returns false for an empty
    /// payload, a pending handoff, or photos the composer has no room for.
    @discardableResult
    func openAssistant(withPhotos handoff: AssistantPhotoHandoff) -> Bool {
        guard !handoff.attachments.isEmpty,
              pendingAssistantPhotoHandoff == nil,
              handoff.attachments.filter(\.isImage).count <= assistantRemainingImageSlots
        else { return false }
        pendingAssistantPhotoHandoff = handoff
        return true
    }

    func updateAssistantImageSlots(_ remaining: Int) {
        assistantRemainingImageSlots = min(AssistantPhotoHandoff.maximumImages, max(0, remaining))
    }

    /// Consume-once: a second caller (tab re-selection, duplicate onChange)
    /// gets nil, so photos are never staged twice.
    func takeAssistantPhotoHandoff() -> AssistantPhotoHandoff? {
        let handoff = pendingAssistantPhotoHandoff
        pendingAssistantPhotoHandoff = nil
        return handoff
    }
}
