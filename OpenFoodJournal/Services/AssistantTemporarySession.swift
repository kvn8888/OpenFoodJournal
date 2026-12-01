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
    }

    let providerName: String
    let modelName: String
    private(set) var draft = ""
    private(set) var messages: [Message] = []
    private(set) var streamingText = ""
    private(set) var isStreaming = false
    private(set) var errorMessage: String?
    private(set) var isEnded = false

    @ObservationIgnored private var history: [ChatModelMessage] = []
    @ObservationIgnored private var proxy: (any ChatModelProxy)?
    @ObservationIgnored private var transport: URLSession?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var turnID: UUID?
    @ObservationIgnored private var historyBytes = 0

    static let maxMessageBytes = 8_000
    static let maxHistoryBytes = 48_000
    static let instructions = """
    You are the OpenFoodJournal Temporary Chat assistant for general nutrition questions.
    Answer only using text supplied in this temporary conversation and your general knowledge.
    You have no access to the user's journal, saved foods, Apple Health, other conversations,
    personal instructions, attachments, web search, or tools. Never claim to have read or
    changed the user's records. Do not ask for credentials. For medical questions, provide
    general educational information, not diagnosis or individualized medical advice.
    Do not promote rapid weight loss, restrictive eating, or unsafe calorie targets. Prioritize adequate nourishment.
    """

    init(providerName: String, modelName: String, proxy: any ChatModelProxy, transport: URLSession? = nil) {
        self.providerName = providerName
        self.modelName = modelName
        self.proxy = proxy
        self.transport = transport
    }

    /// UIKit callbacks belong to this object, never the ordinary draft.
    func updateDraft(_ value: String) {
        guard !isEnded else { return }
        draft = value
    }

    @discardableResult
    func sendDraft() -> Bool {
        guard send(draft) else { return false }
        draft = ""
        return true
    }

    /// Deliberately refuses oversized history rather than secretly saving,
    /// summarizing, or omitting turns. Output and continuations count too.
    @discardableResult
    func send(_ draft: String) -> Bool {
        guard let proxy, !isEnded, !isStreaming else { return false }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        let bytes = text.utf8.count
        guard bytes <= Self.maxMessageBytes else {
            errorMessage = "That message is too long for Temporary Chat. Shorten it and try again."
            return false
        }
        guard historyBytes + bytes <= Self.maxHistoryBytes else {
            errorMessage = "This Temporary Chat has reached its context limit. End it and start another."
            return false
        }

        let userMessage = ChatModelMessage(role: .user, parts: [.text(text)])
        let request = ChatModelRequest(
            systemPrompt: Self.instructions,
            messages: history + [userMessage],
            tools: [],
            maximumOutputTokens: 2_048
        )
        let generation = UUID()
        turnID = generation
        errorMessage = nil
        streamingText = ""
        isStreaming = true
        // The displayed message is provisional until a complete turn succeeds.
        messages.append(Message(role: .user, text: text))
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
                    self.failTurn("Temporary Chat could not return a text-only answer.")
                    return
                }
                let continuations = result.continuations.sorted { $0.ordinal < $1.ordinal }
                var parts = continuations.filter { $0.ordinal < (result.textOrdinal ?? Int.max) }
                    .map(ChatModelPart.providerContinuation)
                parts.append(.text(result.text))
                parts += continuations.filter { $0.ordinal >= (result.textOrdinal ?? Int.max) }
                    .map(ChatModelPart.providerContinuation)
                self.history.append(userMessage)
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
                self.failTurn("The provider did not complete the reply. Try again.")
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
        proxy = nil
        history.removeAll()
        historyBytes = 0
        messages.removeAll()
        draft = ""
        streamingText = ""
        errorMessage = nil
        isStreaming = false
    }

    private func failTurn(_ message: String) {
        if messages.last?.role == .user { messages.removeLast() }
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
