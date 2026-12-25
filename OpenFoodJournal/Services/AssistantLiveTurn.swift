#if DEBUG || PREVIEW
import Foundation

/// One instance per peer connection. A Live event only requests review.
/// The user submits the reviewed text and selected stills to a persistent chat.
@MainActor
final class AssistantLiveTurn {
    enum Failure: Error { case duplicate, closed, busy, rejected, incomplete }
    private var handled = Set<String>()
    private var running: UUID?
    private var closed = false
    private let service: ChatService

    init(service: ChatService) { self.service = service }

    func close() {
        closed = true
        if let running, service.activeRunID == running { service.cancelCurrentRun() }
    }

    /// `onAccepted` runs once the message is saved to the chat. Until then the
    /// caller keeps the reviewed text and photos so nothing is lost.
    func submit(id: String, reviewedText: String, images: [ChatDraftAttachment],
                thread: ChatThread, onAccepted: () -> Void = {}) async throws -> String {
        guard !closed, !Task.isCancelled else { throw Failure.closed }
        guard !id.isEmpty, !handled.contains(id) else { throw Failure.duplicate }
        guard running == nil, !service.hasActiveRun, service.temporarySession == nil else { throw Failure.busy }
        // Guidance for the model goes with the request, never into the
        // user's own message.
        service.liveTurnContext = images.isEmpty
            ? "This request came from a Live call with no new camera images. Any previous photos are historical."
            : "This request came from a Live call. Its photos are user-selected stills in capture order, not a current camera feed. Only use visible or verified nutrient values."
        defer { service.liveTurnContext = nil }
        guard !reviewedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              images.allSatisfy(\.isImage),
              case .accepted(let runID, _) = service.submit(reviewedText, attachments: images, in: thread)
        else { throw Failure.rejected }
        handled.insert(id)
        running = runID
        defer { running = nil }
        onAccepted()
        await service.waitForSubmittedTurn(runID)
        guard !closed, !Task.isCancelled else { throw Failure.closed }
        let messages = thread.safeMessages.filter { $0.runID == runID || $0.toolRecord?.runID == runID }
        guard service.lastError == nil,
              messages.compactMap(\.toolRecord).allSatisfy({ $0.status == .completed }),
              let answer = messages.last(where: { $0.role == .model })?.text, !answer.isEmpty else {
            throw Failure.incomplete
        }
        // UTF-8 bytes conservatively bound the 500-token append. Keep full replies in chat.
        return answer.utf8.count <= 480 ? answer : "The detailed response is in the chat. Please review it there."
    }
}
#endif
