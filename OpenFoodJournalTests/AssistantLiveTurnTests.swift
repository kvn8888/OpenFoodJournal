#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantLiveTurnTests {
    @Test func containerCRUDUsesRegularRegistryAndApprovals() async throws {
        let harness = try ChatTestHarness()
        let live = AssistantLiveTurn(service: harness.service)
        let thread = harness.makeThread()
        let food = SavedFood(name: "Rice", calories: 100, protein: 2, carbs: 21, fat: 1)
        harness.context.insert(food)
        let start: JSONValue = .object([
            "food_id": .string(food.id.uuidString), "start_g": .number(500), "grams_per_serving": .number(50)
        ])
        func perform(_ id: String, _ tool: String, _ args: JSONValue) async throws {
            harness.enqueueToolCall(tool, args: args)
            _ = try await live.submit(id: id, reviewedText: "Exercise " + tool, images: [], thread: thread)
        }
        try await perform("a", "start_container", start)
        let request = try #require(harness.proxy.turns.first?.request)
        #expect(Set(request.tools.map(\.name)) == Set(ChatToolRegistry.all.map(\.name)))
        await #expect(throws: AssistantLiveTurn.Failure.duplicate) {
            try await live.submit(id: "a", reviewedText: "Again", images: [], thread: thread)
        }
        let rows = try harness.context.fetch(FetchDescriptor<TrackedContainer>())
        #expect(rows.count == 1)
        let id = try #require(rows.first?.id.uuidString)
        try await perform("b", "list_containers", .object([:]))
        try await perform("c", "record_container_weight", .object(["container_id": .string(id), "final_g": .number(350)]))
        let target: JSONValue = .object(["container_id": .string(id)])
        harness.permissions.decisions = [.denied]
        await #expect(throws: AssistantLiveTurn.Failure.incomplete) {
            try await perform("d", "delete_container", target)
        }
        #expect(try harness.context.fetchCount(FetchDescriptor<TrackedContainer>()) == 1)
        try await perform("e", "delete_container", target)
        #expect(try harness.context.fetchCount(FetchDescriptor<TrackedContainer>()) == 0)
        #expect(harness.permissions.requests.map(\.toolName) == [
            "start_container", "record_container_weight", "delete_container", "delete_container"
        ])
    }

    @Test func onlyAnAcceptedRequestReleasesTheDraft() async throws {
        let harness = try ChatTestHarness()
        let live = AssistantLiveTurn(service: harness.service)
        let thread = harness.makeThread()
        var accepted = 0
        await #expect(throws: AssistantLiveTurn.Failure.rejected) {
            try await live.submit(id: "same", reviewedText: "  ", images: [], thread: thread) { accepted += 1 }
        }
        #expect(accepted == 0)
        harness.proxy.enqueue(ChatModelTurn(text: "Done."))
        _ = try await live.submit(id: "same", reviewedText: "How am I doing?", images: [], thread: thread) { accepted += 1 }
        #expect(accepted == 1)
        #expect(thread.safeMessages.first { $0.role == .user }?.text == "How am I doing?")
    }

    @Test func endingDuringApprovalCannotCommitAWrite() async throws {
        let harness = try ChatTestHarness(automaticallyDecidesPermissions: false)
        let live = AssistantLiveTurn(service: harness.service)
        let thread = harness.makeThread()
        harness.enqueueToolCall("update_goals", args: .object(["calories": .number(2300)]))
        let job = Task { @MainActor in
            try await live.submit(id: "pending", reviewedText: "Update goal", images: [], thread: thread)
        }
        for _ in 0..<200 where harness.service.pendingPermission == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.service.pendingPermission != nil)
        live.close()
        await #expect(throws: AssistantLiveTurn.Failure.closed) { try await job.value }
        #expect(harness.service.pendingPermission == nil)
        #expect(harness.goals.dailyCalories == 2000)
    }

    @Test func rejectsInvalidArgumentsAndClosedSession() async throws {
        let harness = try ChatTestHarness()
        let live = AssistantLiveTurn(service: harness.service)
        let thread = harness.makeThread()
        harness.enqueueToolCall("delete_container", args: .object(["name": .string("Rice")]))
        await #expect(throws: AssistantLiveTurn.Failure.incomplete) {
            try await live.submit(id: "invalid", reviewedText: "Delete", images: [], thread: thread)
        }
        #expect(harness.permissions.requests.isEmpty)
        live.close()
        await #expect(throws: AssistantLiveTurn.Failure.closed) {
            try await live.submit(id: "late", reviewedText: "Delete", images: [], thread: thread)
        }
        #expect(thread.safeMessages.filter { $0.role == .user }.count == 1)
    }
}
#endif
