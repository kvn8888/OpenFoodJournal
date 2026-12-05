// OpenFoodJournal — Preview-only, in-memory Assistant session.
// No SwiftData, journal data, tool registry, photo store, or diagnostic sink.
import Foundation
import Observation

@MainActor
@Observable
final class AssistantTemporarySession: Identifiable {
    nonisolated let id = UUID()

    struct Message: Identifiable {
        let id = UUID()
        let role: ChatModelMessage.Role
        let text: String
        var attachments: [ChatDraftAttachment] = []
    }

    let providerName: String
    private var stagedComposer = AssistantComposerDraft()
    var composer: AssistantComposerDraft {
        get { stagedComposer }
        set { if !isEnded { stagedComposer = newValue } }
    }
    private(set) var messages: [Message] = []
    private(set) var streamingText = ""
    private(set) var isStreaming = false
    private(set) var errorMessage: String?
    private(set) var isEnded = false

    @ObservationIgnored private var history: [ChatModelMessage] = []
    @ObservationIgnored private let makeProxy: (ChatModelPreference?, URLSession) throws -> any ChatModelProxy
    @ObservationIgnored private var previousModel: String?
    @ObservationIgnored private var transport: URLSession?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var turnID: UUID?
    @ObservationIgnored private var historyBytes = 0

    static let maxMessageBytes = 8_000
    static let maxHistoryBytes = 48_000
    // Encoded photos and PDFs have a separate in-memory budget from transcript text.
    static let maxAttachmentBytes = 48 * 1_024 * 1_024
    static let instructions = """
    You are the OpenFoodJournal Temporary Chat assistant for general nutrition questions.
    Answer using this conversation, any photos or documents the user shares here, and your general knowledge.
    You have no access to the user's journal, saved foods, Apple Health, other conversations,
    personal instructions, web search, or tools. Never claim to have read or
    changed the user's records. Do not ask for credentials. For medical questions, provide
    general educational information, not diagnosis or individualized medical advice.
    Do not promote rapid weight loss, restrictive eating, or unsafe calorie targets. Prioritize adequate nourishment.
    """

    init(providerName: String, transport: URLSession,
         makeProxy: @escaping (ChatModelPreference?, URLSession) throws -> any ChatModelProxy) {
        self.providerName = providerName
        self.transport = transport
        self.makeProxy = makeProxy
    }

    @discardableResult
    func send(_ draft: String, attachments: [ChatDraftAttachment] = [],
              modelPreference: ChatModelPreference? = nil) -> Bool {
        guard let transport, !isEnded, !isStreaming else { return false }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return false }
        let bytes = text.utf8.count
        guard bytes <= Self.maxMessageBytes else {
            errorMessage = "That message is too long for Temporary Chat. Shorten it and try again."
            return false
        }
        guard historyBytes + bytes <= Self.maxHistoryBytes else {
            errorMessage = "This Temporary Chat has reached its context limit. End it and start another."
            return false
        }

        let proxy: any ChatModelProxy
        do {
            proxy = try makeProxy(modelPreference, transport)
        } catch {
            errorMessage = "Check the selected model and API key in Assistant settings and try again."
            return false
        }

        // A following turn resends earlier media, including after switching models.
        let media = messages.flatMap(\.attachments) + attachments
        if let problem = attachmentProblem(media, capabilities: proxy.descriptor.capabilities) {
            errorMessage = problem
            return false
        }

        var userParts = attachments.map { file in
            ChatModelPart.attachment(ChatModelAttachment(data: file.data, mimeType: file.mimeType, filename: file.filename))
        }
        if !text.isEmpty { userParts.insert(.text(text), at: 0) }
        let userMessage = ChatModelMessage(role: .user, parts: userParts)
        let model = proxy.descriptor.deploymentIdentifier
        // Opaque reasoning items belong to their original model. A different
        // model gets the same visible conversation and original attachments.
        let priorMessages = previousModel == model ? history : history.map { message in
            ChatModelMessage(role: message.role, parts: message.parts.filter {
                if case .providerContinuation = $0 { return false }
                return true
            })
        }

        let request = ChatModelRequest(
            systemPrompt: Self.instructions,
            messages: priorMessages + [userMessage],
            tools: [],
            maximumOutputTokens: 2_048
        )
        let generation = UUID()
        turnID = generation
        errorMessage = nil
        streamingText = ""
        isStreaming = true
        // The displayed message is provisional until a complete turn succeeds.
        messages.append(Message(role: .user, text: text, attachments: attachments))
        let submitted = AssistantComposerDraft(text: draft, attachments: attachments)
        task = Task { [weak self] in
            do {
                let result = try await proxy.streamTurn(request: request) { [weak self] event in
                    guard let self, self.turnID == generation, !self.isEnded else { return }
                    if case .visibleText(let text) = event {
                        self.streamingText = text
                    }
                }
                try Task.checkCancellation()
                guard let self, self.turnID == generation, !self.isEnded else { return }
                // Never execute or replay an unexpected provider function call.
                guard result.calls.isEmpty, !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    self.failTurn("The provider did not return a reply.", restoring: submitted)
                    return
                }
                let continuations = result.continuations.sorted { $0.ordinal < $1.ordinal }
                var parts = continuations.filter { $0.ordinal < (result.textOrdinal ?? Int.max) }
                    .map(ChatModelPart.providerContinuation)
                parts.append(.text(result.text))
                parts += continuations.filter { $0.ordinal >= (result.textOrdinal ?? Int.max) }
                    .map(ChatModelPart.providerContinuation)
                self.history = priorMessages + [userMessage]
                self.previousModel = model
                self.history.append(ChatModelMessage(role: .model, parts: parts))
                self.historyBytes += bytes + result.text.utf8.count + continuations.reduce(0) {
                    $0 + $1.payload.jsonString.utf8.count
                }
                self.messages.append(Message(role: .model, text: result.text))
                self.finishTurn()
            } catch {
                guard let self, self.turnID == generation, !self.isEnded else { return }
                // Provider bodies/errors may contain submitted text. Do not log
                // or persist them; offer a neutral local error instead.
                if !media.isEmpty, let providerError = error as? ChatError,
                   case .serverError(let code, _) = providerError, [400, 413, 415, 422].contains(code) {
                    self.failTurn("The provider rejected these attachments. Check the model’s supported files and size limit.", restoring: submitted)
                } else {
                    self.failTurn("The provider did not complete the reply. Try again.", restoring: submitted)
                }
            }
        }
        return true
    }

    /// Stop discards the incomplete user/model pair so the next request starts
    /// from the last complete boundary. No retries are automatic.
    func stop() {
        guard isStreaming else { return }
        task?.cancel()
        failTurn("Reply stopped. The unfinished exchange was discarded.")
    }

    func end() {
        isEnded = true
        turnID = nil
        task?.cancel()
        task = nil
        transport?.invalidateAndCancel()
        transport = nil
        history.removeAll()
        historyBytes = 0
        previousModel = nil
        messages.removeAll()
        stagedComposer = AssistantComposerDraft()
        streamingText = ""
        errorMessage = nil
        isStreaming = false
    }

    private func attachmentProblem(_ media: [ChatDraftAttachment], capabilities: ChatModelCapabilities) -> String? {
        guard media.filter(\.isImage).count <= AssistantImageLimits.maximumImages else {
            return "Choose up to \(AssistantImageLimits.maximumImages) images per message."
        }
        guard media.reduce(0, { $0 + $1.data.count }) <= Self.maxAttachmentBytes else {
            return "The attachments exceed this Temporary Chat’s memory limit. Remove a file or start a new chat."
        }
        for file in media {
            guard !file.data.isEmpty else {
                return "An attachment is empty. Remove it and try again."
            }
            let supported = file.isImage
                ? capabilities.supportsImages
                : file.mimeType == "application/pdf" && capabilities.supportsPDFs
            guard supported else {
                return "The selected model does not support this attachment type. Choose another model or remove the attachment."
            }
        }
        return nil
    }

    private func failTurn(_ message: String, restoring submitted: AssistantComposerDraft? = nil) {
        if messages.last?.role == .user { messages.removeLast() }
        if let submitted, composer.text.isEmpty, composer.attachments.isEmpty {
            composer = submitted
        }
        errorMessage = message
        finishTurn()
    }

    private func finishTurn() {
        turnID = nil
        task = nil
        streamingText = ""
        isStreaming = false
    }
}
