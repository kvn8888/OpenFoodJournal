#if DEBUG
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantMemoryTests {
    @Test func suggestionsToleratePackagingAndReportNothingFound() async throws {
        let fenced = "```json\n{\"topic\":\"Units\",\"preference\":\"Grams first\"}\n```"
        #expect(AssistantPreference(suggestion: fenced) == AssistantPreference(topic: "Units", preference: "Grams first"))
        #expect(AssistantPreference(suggestion: "No preference here") == nil)
        let harness = try ChatTestHarness()
        harness.service.memoryStore = AssistantMemory(root: URL.temporaryDirectory, owner: { "one" })
        harness.proxy.enqueue(ChatModelTurn(text: "{}"))
        await #expect(throws: AssistantMemory.Failure.nothingFound) {
            try await harness.service.proposePreference(from: "I had toast", topics: [])
        }
    }

    @Test func reviewedPreferenceSurvivesRelaunchAndIsScoped() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let harness = try ChatTestHarness()
        let storage = AssistantMemory(root: root, owner: { "one" })
        harness.service.memoryStore = storage
        let store = try #require(harness.service.memory)
        let empty = try await store.read()
        harness.proxy.enqueue(ChatModelTurn(text: #"{"topic":"Recipe format","preference":"List substitutions first","keywords":"recipe recipes cook"}"#))
        let rule = try await harness.service.proposePreference(
            from: "From now on, start recipes with substitutions.", topics: [])
        #expect(try await store.read().rules.isEmpty)
        let first = try await store.change(empty, saving: rule)
        harness.service.memoryStore = AssistantMemory(root: root, owner: { "one" })
        let restored = try #require(harness.service.memory)
        harness.proxy.enqueue(ChatModelTurn(text: "Try oats."))
        await harness.service.send("What should I cook?", in: harness.makeThread())
        #expect(harness.proxy.turns.last?.request.systemPrompt.contains("List substitutions first") == true)
        #expect(await restored.context(for: "Yesterday's total").isEmpty)
        let live = AssistantLiveTurn(service: harness.service)
        harness.proxy.enqueue(ChatModelTurn(text: "Try beans."))
        _ = try await live.submit(id: "recipe", reviewedText: "Suggest a recipe", images: [], thread: harness.makeThread())
        #expect(harness.proxy.turns.last?.request.systemPrompt.contains("List substitutions first") == true)
        #expect(harness.service.beginTemporaryChat())
        let temporary = try #require(harness.service.temporarySession)
        harness.proxy.enqueue(ChatModelTurn(text: "Try rice."))
        #expect(temporary.send("Suggest a recipe"))
        for _ in 0..<200 where temporary.isStreaming { try await Task.sleep(for: .milliseconds(10)) }
        #expect(harness.proxy.turns.last?.request.systemPrompt == AssistantTemporarySession.instructions)
        await #expect(throws: AssistantMemory.Failure.unavailable) {
            try await harness.service.proposePreference(from: "Remember this", topics: [])
        }
        harness.service.endTemporaryChat()
        let secondProvider = try ChatTestHarness(provider: .openAI)
        secondProvider.service.memoryStore = storage
        let isolated = try #require(secondProvider.service.memory)
        #expect(await isolated.context(for: "recipe").isEmpty)
        harness.service.memoryStore = AssistantMemory(root: root, owner: { "two" })
        let other = try #require(harness.service.memory)
        #expect(await other.context(for: "recipe").isEmpty)
        await #expect(throws: AssistantMemory.Failure.self) { try await other.change(first, saving: rule) }
        var updated = rule
        updated.preference = "List substitutions last"
        let second = try await restored.change(first, saving: updated)
        #expect(second.rules == [updated])
        await #expect(throws: AssistantMemory.Failure.changed) { try await restored.change(first, saving: rule) }
        #expect(await restored.context(for: "recipes").contains("substitutions last"))
        _ = try await restored.change(second, removing: rule.id)
        #expect(await store.context(for: "cook").isEmpty)
    }
}
#endif
