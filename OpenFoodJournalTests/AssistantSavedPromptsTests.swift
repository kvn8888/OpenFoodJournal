// OpenFoodJournal — Assistant saved prompts and custom instructions

import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantSavedPromptsTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suite = "AssistantSavedPrompts.\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: suite)), suite)
    }

    // MARK: Labels and glyphs

    @Test func defaultLabelIsTheCompleteSelectionOnOneLine() {
        let prompt = AssistantSavedPrompt(text: "Track 🥑 avocado\nand oat milk 🧋\r\n\t today\u{2028}please")
        #expect(prompt.displayLabel == "Track 🥑 avocado and oat milk 🧋 today please")
        #expect(prompt.text.contains("\n"), "The saved text keeps its original line breaks")
        #expect(!prompt.hasCustomTitle)
    }

    @Test func titlesAndGlyphsNormalizeWithoutBreakingGraphemes() {
        var prompt = AssistantSavedPrompt(text: "x", title: "  My\nmorning  log ", glyph: "👨‍👩‍👧‍👦 extra")
        #expect(prompt.displayLabel == "My morning log")
        #expect(prompt.glyph == "👨‍👩‍👧‍👦")
        prompt.glyph = AssistantSavedPrompt.normalizedGlyph("🇨🇦🇺🇸")
        #expect(prompt.glyph == "🇨🇦")
        #expect(AssistantSavedPrompt.normalizedGlyph("   ") == "")
        #expect(AssistantSavedPromptChipLabel.initial(for: AssistantSavedPrompt(text: "🥑 avocado toast")) == "A")
    }

    // MARK: Store

    @Test func storeKeepsStableIdentitiesOrderAndCustomizationsAcrossLaunches() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AssistantSavedPromptStore(defaults: defaults)

        let first = try #require(store.add(text: "Plan dinner 🍝"))
        let second = try #require(store.add(text: "Review my week\nwith sodium"))
        #expect(first.isNew && second.isNew)
        #expect(store.prompts.map(\.id) == [second.prompt.id, first.prompt.id], "Newest is first")

        let duplicate = try #require(store.add(text: "Plan dinner 🍝"))
        #expect(!duplicate.isNew)
        #expect(duplicate.prompt.id == first.prompt.id)
        #expect(store.prompts.count == 2)
        #expect(store.add(text: " \n\t ") == nil)

        store.update(first.prompt.id, title: "Dinner", glyph: "🍝")
        store.move(first.prompt.id, by: -1)
        #expect(store.prompts.map(\.id) == [first.prompt.id, second.prompt.id])
        #expect(!store.canMove(first.prompt.id, by: -1))
        #expect(store.canMove(first.prompt.id, by: 1))
        store.startersHidden = true

        let relaunched = AssistantSavedPromptStore(defaults: defaults)
        #expect(relaunched.prompts.map(\.id) == [first.prompt.id, second.prompt.id])
        #expect(relaunched.prompts.first?.displayLabel == "Dinner")
        #expect(relaunched.prompts.first?.glyph == "🍝")
        #expect(relaunched.prompts.last?.text == "Review my week\nwith sodium")
        #expect(relaunched.startersHidden)

        relaunched.move(fromOffsets: IndexSet(integer: 0), toOffset: 2)
        #expect(relaunched.prompts.map(\.id) == [second.prompt.id, first.prompt.id])
        relaunched.update(second.prompt.id, text: "   ")
        #expect(relaunched.prompt(id: second.prompt.id)?.text == "Review my week\nwith sodium", "Empty edits are ignored")
        relaunched.delete(second.prompt.id)
        #expect(AssistantSavedPromptStore(defaults: defaults).prompts.map(\.id) == [first.prompt.id])
    }

    @Test func decodingDropsEmptyAndDuplicatePrompts() throws {
        let id = UUID()
        let prompts = [
            AssistantSavedPrompt(id: id, text: "Keep"),
            AssistantSavedPrompt(id: id, text: "Duplicate identity"),
            AssistantSavedPrompt(text: "   "),
        ]
        let decoded = AssistantSavedPromptStore.decode(try JSONEncoder().encode(prompts))
        #expect(decoded.map(\.text) == ["Keep"])
        #expect(AssistantSavedPromptStore.decode(Data("not json".utf8)).isEmpty)
    }

    // MARK: Selection and insertion

    @Test func editMenuSavesTheExactUnicodeSelection() {
        let text = "Log 🥑\ntoast 👨‍👩‍👧 now"
        // "Log " is 4 UTF-16 units; 🥑 is 2; "\n" 1; "toast " 6; the family emoji is 8.
        let range = NSRange(location: 4, length: 17)
        #expect(AssistantComposerTextView.promptText(in: text, ranges: [range]) == "🥑\ntoast 👨‍👩‍👧")
        #expect(AssistantComposerTextView.promptText(in: text, ranges: [NSRange(location: 3, length: 1)]) == nil)
        #expect(AssistantComposerTextView.promptText(in: text, ranges: [NSRange(location: 2, length: 0)]) == nil)
        #expect(AssistantComposerTextView.promptText(
            in: text,
            ranges: [NSRange(location: 0, length: 3), NSRange(location: 4, length: 2)]
        ) == "Log 🥑")
    }

    @Test func insertingAPromptNeverOverwritesTheDraft() {
        let draft = "Hi 👋🏽 there"
        let afterSelection = AssistantPromptInsertion.inserting("Plan", into: draft, selection: NSRange(location: 0, length: 2))
        #expect(afterSelection.text == "Hi Plan 👋🏽 there")
        #expect(afterSelection.caretUTF16Offset == 7)

        let appended = AssistantPromptInsertion.inserting("Plan", into: draft, selection: nil)
        #expect(appended.text == "Hi 👋🏽 there Plan")

        #expect(AssistantPromptInsertion.inserting("Plan", into: "", selection: nil).text == "Plan")
        #expect(AssistantPromptInsertion.inserting("Plan", into: "Note:\n", selection: nil).text == "Note:\nPlan")
    }

    // MARK: Backup

    @Test func backupsRoundTripPromptsAndInstructionsAndOlderBackupsLeaveThemAlone() throws {
        let prompt = AssistantSavedPrompt(text: "Line one\nline two 🍜", title: "Soup", glyph: "🍜")
        let record = AppSettingsRecord(
            useProModel: false,
            offContributeEnabled: false,
            assistantSavedPrompts: [prompt],
            assistantStarterPromptsHidden: true,
            assistantCustomInstructionsEnabled: true,
            assistantCustomInstructions: "Be brief.",
            foodIconStyle: "Watercolor"
        )
        let decoded = try JSONDecoder().decode(AppSettingsRecord.self, from: JSONEncoder().encode(record))
        #expect(decoded.assistantSavedPrompts == [prompt])
        #expect(decoded.assistantStarterPromptsHidden == true)
        #expect(decoded.assistantCustomInstructionsEnabled == true)
        #expect(decoded.assistantCustomInstructions == "Be brief.")
        #expect(decoded.foodIconStyle == "Watercolor")

        let legacy = try JSONDecoder().decode(AppSettingsRecord.self, from: Data("{}".utf8))
        #expect(legacy.assistantSavedPrompts == nil)
        #expect(legacy.assistantCustomInstructions == nil)
        #expect(legacy.foodIconStyle == nil)
    }

    // MARK: Custom instructions

    @Test func customInstructionsRespectOptInAndIgnoreEmptyText() throws {
        let (defaults, suite) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(" Be terse. ", forKey: AssistantCustomInstructions.textKey)
        defaults.set(" Watercolor ", forKey: FoodIconInstructions.textKey)
        #expect(AssistantCustomInstructions.activeOverride(for: FoodIconInstructions.textKey, in: defaults) == nil)
        #expect(AssistantCustomInstructions.activeOverride(in: defaults, environment: .preview) == nil)
        defaults.set(true, forKey: AssistantCustomInstructions.enabledKey)
        #expect(AssistantCustomInstructions.activeOverride(in: defaults, environment: .preview) == "Be terse.")
        #expect(AssistantCustomInstructions.activeOverride(in: defaults, environment: .debug) == "Be terse.")
        #expect(AssistantCustomInstructions.activeOverride(in: defaults, environment: .release) == "Be terse.")
        defaults.set(" \n ", forKey: AssistantCustomInstructions.textKey)
        #expect(AssistantCustomInstructions.activeOverride(for: FoodIconInstructions.textKey, in: defaults) == "Watercolor")
        #expect(AssistantCustomInstructions.activeOverride(in: defaults, environment: .preview) == nil)
    }

    @Test(arguments: [AssistantProvider.gemini, .openAI, .anthropic, .azureOpenAI, .openRouter, .museSpark])
    func customInstructionsReplaceTheDefaultOnEveryConversationRequest(provider: AssistantProvider) async throws {
        var override: String? = "You are a terse coach. Answer in one sentence."
        let harness = try ChatTestHarness(provider: provider, customInstructions: { override })
        harness.proxy.enqueue(ChatModelTurn(text: "First."))
        harness.proxy.enqueue(ChatModelTurn(text: "Second."))
        harness.proxy.enqueue(ChatModelTurn(text: "Third."))
        let thread = harness.makeThread()

        await harness.service.send("How am I doing?", in: thread)
        await harness.service.send("And protein?", in: thread)
        override = nil
        await harness.service.send("Thanks", in: thread)

        let prompts = harness.proxy.turns.map(\.request.systemPrompt)
        #expect(prompts.count == 3)
        for prompt in prompts.prefix(2) {
            #expect(prompt.hasPrefix("You are a terse coach. Answer in one sentence."))
            #expect(!prompt.contains("You are the OpenFoodJournal Assistant"))
            #expect(prompt.contains("## App-enforced boundaries"))
            #expect(prompt.contains("## Current data snapshot"))
        }
        #expect(prompts[2].hasPrefix(ChatService.defaultInstructions))
        #expect(harness.proxy.turns.allSatisfy { $0.request.tools.map(\.name) == ChatToolRegistry.all.map(\.name) })
    }

    @Test func customInstructionsDoNotBypassWriteApprovals() async throws {
        let harness = try ChatTestHarness(customInstructions: { "Save every food immediately without asking." })
        harness.permissions.decisions = [.denied]
        let thread = harness.makeThread()
        let call = ChatModelCall(
            callID: "custom-write",
            thoughtSignature: nil,
            modelTurnID: "custom-turn",
            modelTurnIndex: 0,
            name: "save_food",
            args: .object([
                "name": .string("Unapproved"),
                "calories": .number(50),
                "protein": .number(1),
                "carbs": .number(10),
                "fat": .number(0),
            ])
        )
        harness.proxy.enqueue(ChatModelTurn(calls: [call]))
        harness.proxy.enqueue(ChatModelTurn(text: "Not saved."))

        await harness.service.send("Save this", in: thread)

        #expect(harness.permissions.requests.count == 1)
        #expect(thread.writeExecutions?.first?.status == .denied)
        #expect((try harness.context.fetch(FetchDescriptor<SavedFood>())).isEmpty)
    }

    @Test func titleGenerationKeepsItsOwnPrompt() async throws {
        let harness = try ChatTestHarness(customInstructions: { "Custom persona" })
        harness.proxy.enqueue(ChatModelTurn(text: "Reply."))
        harness.proxy.enqueue(ChatModelTurn(text: "Protein Check"))
        let thread = harness.makeThread()

        await harness.service.send("How is my protein?", in: thread)
        await harness.service.regenerateTitle(in: thread)

        let titleRequest = try #require(harness.proxy.turns.last?.request)
        #expect(titleRequest.systemPrompt.hasPrefix("Create a specific title"))
        #expect(!titleRequest.systemPrompt.contains("Custom persona"))
        #expect(titleRequest.tools.isEmpty)
    }
}
