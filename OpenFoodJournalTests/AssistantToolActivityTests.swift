import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantToolActivityTests {
    @Test func lifecycleUpdatesShareARowButSeparateCallsAndTurnsDoNot() {
        func tool(_ id: String, _ status: ChatToolRecord.Status) -> ChatMessage {
            let message = ChatMessage(role: .tool, text: "Searched for pie")
            message.setToolRecord(.init(callID: id, name: "web_search", argsJSON: "{}", resultJSON: "{}",
                                        status: status, summary: message.text))
            return message
        }
        let queue = tool("1", .queued)
        let answer = ChatMessage(role: .model, text: "Answer")
        let next = ChatMessage(role: .user, text: "Search again")
        let rows = AssistantActivityRow.project([queue, tool("2", .running), tool("1", .completed),
                                                 tool("1", .queued), answer, next, tool("1", .failed)])
        #expect(rows.count == 4)
        #expect(rows.first?.calls.map(\.record.status) == [.completed, .running])
        #expect(rows.first?.calls.first?.id == queue.id)
        #expect(rows.last?.calls.first?.record.status == .failed)
    }
}
