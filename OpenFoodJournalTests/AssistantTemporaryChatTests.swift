// OpenFoodJournal — Temporary Chat is not a filtered persistent conversation.
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantTemporaryChatTests {
    @Test func textOnlyMultiturnHasNoPersistentArtifactsOrDiagnostics() async throws {
        let harness = try ChatTestHarness(customInstructions: { "DURABLE_CUSTOM_INSTRUCTIONS" })
        let normal = harness.makeThread(title: "Existing normal thread")
        let durable = ChatMessage(role: .user, text: "DURABLE_NORMAL_CONTENT")
        durable.thread = normal
        harness.context.insert(durable)
        try harness.context.save()

        harness.proxy.enqueue(ChatModelTurn(text: "Temporary first answer", usage: ChatTokenUsage(input: 7, output: 6)))
        harness.proxy.enqueue(ChatModelTurn(text: "Temporary second answer"))
        #expect(harness.service.beginTemporaryChat())
        let temporary = try #require(harness.service.temporarySession)
        #expect(!harness.service.beginTemporaryChat())
        let blocked = harness.service.submit("blocked normal send", in: normal)
        if case .rejectedBusy = blocked {} else { Issue.record("Normal sends must not cross the temporary session gate") }

        temporary.updateDraft("Temporary first question")
        #expect(temporary.draft == "Temporary first question")
        #expect(temporary.sendDraft())
        #expect(temporary.draft.isEmpty)
        try await waitForReply(temporary)
        #expect(temporary.send("Temporary second question"))
        try await waitForReply(temporary)

        let request = try #require(harness.proxy.turns.last?.request)
        #expect(request.tools.isEmpty)
        #expect(request.systemPrompt == AssistantTemporarySession.instructions)
        #expect(!request.systemPrompt.contains("DURABLE_CUSTOM_INSTRUCTIONS"))
        #expect(request.messages == [
            ChatModelMessage(role: .user, parts: [.text("Temporary first question")]),
            ChatModelMessage(role: .model, parts: [.text("Temporary first answer")]),
            ChatModelMessage(role: .user, parts: [.text("Temporary second question")]),
        ])
        #expect(temporary.messages.count == 4)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatThread>()) == 1)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatMessage>()) == 1)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatAttachment>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatSourceArtifact>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatContextCheckpoint>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatAgentRun>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatWriteExecutionRecord>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatUsageDailyAggregate>()) == 0)
        #expect(harness.diagnostics.events.isEmpty)
        #expect(harness.proxy.searches.isEmpty)

        temporary.updateDraft("Unsent private draft")
        harness.service.endTemporaryChat()
        #expect(temporary.draft.isEmpty)
        temporary.updateDraft("Late UIKit callback")
        #expect(temporary.draft.isEmpty)
        #expect(temporary.messages.isEmpty)
        #expect(temporary.isEnded)
        #expect(!temporary.send("Stale send"))
        #expect(harness.service.temporarySession == nil)
        #expect(harness.service.beginTemporaryChat())
        let newSession = try #require(harness.service.temporarySession)
        #expect(newSession.id != temporary.id)
        #expect(newSession.messages.isEmpty)
        #expect(newSession.draft.isEmpty)
        #expect(try harness.context.fetch(FetchDescriptor<ChatMessage>()).map(\.text) == ["DURABLE_NORMAL_CONTENT"])
        harness.service.endTemporaryChat()
        // Ordinary persistence and tool registry are unchanged when the gate is released.
        harness.proxy.enqueue(ChatModelTurn(text: "Normal answer"))
        await harness.service.send("Normal question", in: normal)
        #expect(normal.safeMessages.last?.text == "Normal answer")
        #expect(harness.proxy.turns.last?.request.tools.isEmpty == false)
    }

    @Test func unsentAndRejectedDraftStaySessionOwnedAndDisappearOnEnd() throws {
        let harness = try ChatTestHarness()
        #expect(harness.service.beginTemporaryChat())
        let session = try #require(harness.service.temporarySession)
        let longDraft = String(repeating: "p", count: AssistantTemporarySession.maxMessageBytes + 1)
        session.updateDraft(longDraft)
        #expect(!session.sendDraft())
        #expect(session.draft == longDraft)
        #expect(session.messages.isEmpty)
        #expect(harness.proxy.turns.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatMessage>()) == 0)
        harness.service.endTemporaryChat()
        session.updateDraft("Late marked text")
        #expect(session.draft.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatThread>()) == 0)
        #expect(harness.diagnostics.events.isEmpty)
    }

    @Test func unexpectedProviderToolCallIsNotExecutedOrReplayed() async throws {
        let harness = try ChatTestHarness()
        harness.proxy.enqueue(ChatModelTurn(
            text: "Unexpected function call",
            calls: [ChatModelCall(callID: "call", thoughtSignature: nil, modelTurnID: "turn", modelTurnIndex: 0,
                                  name: "log_entry", args: .object([:]))]
        ))
        #expect(harness.service.beginTemporaryChat())
        let temporary = try #require(harness.service.temporarySession)
        #expect(temporary.send("Try a tool"))
        try await waitForReply(temporary)
        #expect(temporary.messages.isEmpty)
        #expect(temporary.errorMessage != nil)
        #expect(try harness.context.fetchCount(FetchDescriptor<NutritionEntry>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatWriteExecutionRecord>()) == 0)
        #expect(harness.diagnostics.events.isEmpty)
        harness.proxy.enqueue(ChatModelTurn(text: "Text only"))
        #expect(temporary.send("New question"))
        try await waitForReply(temporary)
        #expect(harness.proxy.turns.last?.request.messages.count == 1)
        harness.service.endTemporaryChat()
    }

    @Test func backgroundClearsInFlightTemporaryTextAndRestoresNormalGate() async throws {
        let harness = try ChatTestHarness()
        harness.proxy.nextTurnDelayNanoseconds = 2_000_000_000
        harness.proxy.preResultEvents = [.visibleText("Provisional private content")]
        #expect(harness.service.beginTemporaryChat())
        let temporary = try #require(harness.service.temporarySession)
        #expect(temporary.send("Private in-flight question"))
        for _ in 0..<100 where temporary.streamingText.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(temporary.isStreaming)
        harness.service.applicationDidEnterBackground()
        #expect(harness.service.temporarySession == nil)
        #expect(temporary.isEnded)
        #expect(temporary.messages.isEmpty)
        #expect(temporary.streamingText.isEmpty)
        #expect(!temporary.isStreaming)
        try await Task.sleep(for: .milliseconds(30))
        #expect(temporary.messages.isEmpty)
        #expect(harness.diagnostics.events.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatMessage>()) == 0)
        harness.service.applicationDidBecomeActive()
        #expect(harness.service.beginTemporaryChat())
        harness.service.endTemporaryChat()
    }

    @Test func experimentSelectionDefaultsToCurrentCustomAndCannotAffectRelease() {
        #expect(AssistantComposerMenuExperiment.resolved(stored: "unknown", environment: .preview) == .custom)
        for variant in AssistantComposerMenuExperiment.allCases {
            #expect(AssistantComposerMenuExperiment.resolved(stored: variant.rawValue, environment: .release) == .custom)
        }
        for variant in [AssistantComposerMenuExperiment.sourceBeforeGlass, .sourceAfterGlass] {
            #expect(AssistantComposerMenuExperiment.resolved(stored: variant.rawValue, environment: .preview, supportsMatchedSourceExperiment: false) == .custom)
            #expect(AssistantComposerMenuExperiment.resolved(stored: variant.rawValue, environment: .preview, supportsMatchedSourceExperiment: true) == variant)
        }
    }

    private func waitForReply(_ session: AssistantTemporarySession) async throws {
        for _ in 0..<200 where session.isStreaming {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!session.isStreaming)
    }
}
