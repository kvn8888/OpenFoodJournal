// OpenFoodJournal — Temporary Chat is not a filtered persistent conversation.
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantTemporaryChatTests {
    @Test func temporarySessionSharesTenImageLimitWithoutPersistingMedia() async throws {
        let harness = try ChatTestHarness()
        #expect(harness.service.beginTemporaryChat())
        let session = try #require(harness.service.temporarySession)
        let photos = (0..<11).map { index in
            ChatDraftAttachment(data: Data([UInt8(index)]), mimeType: "image/jpeg", filename: "photo-\(index).jpg")
        }
        #expect(!session.send("Too many", attachments: photos))
        #expect(session.messages.isEmpty)
        #expect(harness.proxy.turns.isEmpty)
        harness.proxy.enqueue(ChatModelTurn(text: "Reply"))
        #expect(session.send("Ten photos", attachments: Array(photos.prefix(10))))
        try await waitForReply(session)
        #expect(session.messages.first?.attachments.count == 10)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatAttachment>()) == 0)
        harness.service.endTemporaryChat()
    }

    @Test func multimodalFollowUpHasNoPersistentArtifactsOrDiagnostics() async throws {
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

        let photo = ChatDraftAttachment(data: Data([0x01, 0x02]), mimeType: "image/jpeg", filename: "label.jpg")
        let pdf = ChatDraftAttachment(data: Data("%PDF".utf8), mimeType: "application/pdf", filename: "menu.pdf")
        #expect(temporary.send("", attachments: [photo, pdf]))
        try await waitForReply(temporary)
        #expect(temporary.send("Temporary second question"))
        try await waitForReply(temporary)

        let request = try #require(harness.proxy.turns.last?.request)
        #expect(request.tools.isEmpty)
        #expect(request.systemPrompt == AssistantTemporarySession.instructions)
        #expect(!request.systemPrompt.contains("DURABLE_CUSTOM_INSTRUCTIONS"))
        #expect(request.messages == [
            ChatModelMessage(role: .user, parts: [
                .attachment(.init(data: photo.data, mimeType: "image/jpeg", filename: "label.jpg")),
                .attachment(.init(data: pdf.data, mimeType: "application/pdf", filename: "menu.pdf"))
            ]),
            ChatModelMessage(role: .model, parts: [.text("Temporary first answer")]),
            ChatModelMessage(role: .user, parts: [.text("Temporary second question")]),
        ])
        #expect(temporary.messages.count == 4)
        #expect(temporary.messages.first?.attachments.map(\.id) == [photo.id, pdf.id])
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

        temporary.composer.text = "Unsent private draft"
        temporary.composer.attachments = [photo]
        harness.service.endTemporaryChat()
        #expect(temporary.composer.text.isEmpty)
        temporary.composer.text = "Late UIKit callback"
        temporary.composer.attachments = [pdf]
        #expect(temporary.composer.attachments.isEmpty)
        #expect(temporary.composer.text.isEmpty)
        #expect(temporary.messages.isEmpty)
        #expect(temporary.isEnded)
        #expect(!temporary.send("Stale send"))
        #expect(harness.service.temporarySession == nil)
        #expect(harness.service.beginTemporaryChat())
        let newSession = try #require(harness.service.temporarySession)
        #expect(newSession.id != temporary.id)
        #expect(newSession.messages.isEmpty)
        #expect(newSession.composer.text.isEmpty)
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
        session.composer.text = longDraft
        #expect(!session.send(session.composer.text))
        #expect(session.composer.text == longDraft)
        #expect(session.messages.isEmpty)
        #expect(harness.proxy.turns.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatMessage>()) == 0)
        harness.service.endTemporaryChat()
        session.composer.text = "Late marked text"
        #expect(session.composer.text.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatThread>()) == 0)
        #expect(harness.diagnostics.events.isEmpty)
    }

    @Test func unsupportedAndOversizedAttachmentsAreRejectedBeforeSending() throws {
        let harness = try ChatTestHarness()
        #expect(harness.service.beginTemporaryChat())
        let session = try #require(harness.service.temporarySession)
        let unsupported = ChatDraftAttachment(data: Data([0x01]), mimeType: "audio/mpeg", filename: "audio.mp3")
        #expect(!session.send("", attachments: [unsupported]))
        #expect(session.errorMessage?.contains("attachment type") == true)
        let megabyte = ChatDraftAttachment(data: Data(repeating: 0x41, count: 1_048_576), mimeType: "application/pdf", filename: "sample.pdf")
        let oversized = Array(repeating: megabyte, count: AssistantTemporarySession.maxAttachmentBytes / megabyte.data.count + 1)
        #expect(!session.send("", attachments: oversized))
        #expect(session.errorMessage?.contains("memory limit") == true)
        #expect(!session.send(" "))
        #expect(harness.proxy.turns.isEmpty)
        #expect(session.messages.isEmpty)
    }

    @Test func switchingModelsReplaysMediaAndVisibleRepliesWithoutForeignContinuations() async throws {
        let proxy = ScriptedChatModelProxy()
        let continuation = ChatProviderContinuation(providerID: "openAI", modelTurnID: "turn", ordinal: 0,
                                                   kind: "reasoning", payload: .object([:]))
        proxy.enqueue(ChatModelTurn(text: "Reply", continuations: [continuation]))
        proxy.enqueue(ChatModelTurn(text: "Follow-up reply"))
        let session = AssistantTemporarySession(providerName: "OpenAI", transport: URLSession(configuration: .ephemeral)) { preference, _ in
            let model = preference == .smart ? "smart-model" : "fast-model"
            let selection = AssistantModelSelection(descriptor: ChatModelCatalog.descriptor(provider: .openAI, model: model),
                                                   endpoint: nil, routingMode: .automatic)
            proxy.configure(for: selection, apiKey: "fixture")
            return proxy
        }
        let photo = ChatDraftAttachment(data: Data([0x01]), mimeType: "image/jpeg", filename: "food.jpg")
        #expect(session.send("What is this?", attachments: [photo], modelPreference: .fast))
        try await waitForReply(session)
        #expect(session.send("Which ingredient is visible?", modelPreference: .smart))
        try await waitForReply(session)
        #expect(proxy.turns.map(\.model) == ["fast-model", "smart-model"])
        let messages = try #require(proxy.turns.last?.request.messages)
        #expect(messages[0].parts == [.text("What is this?"), .attachment(.init(data: photo.data, mimeType: photo.mimeType, filename: photo.filename))])
        #expect(messages[1].parts == [.text("Reply")])
        session.end()
    }

    @Test func failedUploadRestoresTheSubmittedDraftUnlessTheComposerHasNewInput() async throws {
        let harness = try ChatTestHarness()
        #expect(harness.service.beginTemporaryChat())
        let session = try #require(harness.service.temporarySession)
        let photo = ChatDraftAttachment(data: Data([1, 2, 3]), mimeType: "image/jpeg", filename: "private.jpg")
        let text = "  Look at my photo  "
        harness.proxy.enqueue(error: ChatError.serverError(415, "Private provider payload"))
        #expect(session.send(text, attachments: [photo]))
        try await waitForReply(session)
        #expect(session.messages.isEmpty)
        #expect(session.composer.text == text)
        #expect(session.composer.attachments.map(\.id) == [photo.id])
        #expect(session.errorMessage?.contains("rejected these attachments") == true)

        harness.proxy.enqueue(error: ChatError.invalidResponse)
        #expect(session.send(session.composer.text, attachments: session.composer.attachments))
        // The composer clears after acceptance, then the user starts a new draft.
        session.composer = AssistantComposerDraft(text: "Next question")
        try await waitForReply(session)
        #expect(session.composer.text == "Next question")
        #expect(session.composer.attachments.isEmpty)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatMessage>()) == 0)
        #expect(try harness.context.fetchCount(FetchDescriptor<ChatAttachment>()) == 0)
        #expect(harness.diagnostics.events.isEmpty)
        harness.service.endTemporaryChat()
        #expect(session.composer.text.isEmpty)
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
        let photo = ChatDraftAttachment(data: Data([1]), mimeType: "image/png", filename: "private.png")
        #expect(temporary.send("Private in-flight question", attachments: [photo]))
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
