#if DEBUG
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantLiveConnectionTests {
    private let offer = "v=0\r\nm=audio 9\r\nm=video 9\r\na=rtpmap:99 H264/90000"

    @Test func usesTheSavedKeyShapeAndOnlyOpenAI() {
        #expect(AssistantLiveConnection.endpoint.host() == "api.openai.com")
        #expect(AssistantLiveConnection.endpoint.scheme == "https")
        #expect(AssistantLiveConnection(key: nil) == nil)
        #expect(AssistantLiveConnection(key: " \n") == nil)
        #expect(AssistantLiveConnection(key: "test key") == nil)
        #expect(AssistantLiveConnection(key: "test-key\n") != nil)
    }

    @Test func requestAsksForUnstoredClientDelegatedLive() throws {
        let body = try AssistantLiveConnection.body(offer: offer)
        let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let session = try #require(json["session"] as? [String: Any])
        #expect(session["model"] as? String == "gpt-live-1.2")
        #expect(session["store"] as? Bool == false)
        #expect((session["delegation"] as? [String: Any])?["type"] as? String == "client")
        #expect((json["transport"] as? [String: Any])?["sdp"] as? String == offer)
        #expect(throws: AssistantLiveConnection.Failure.self) { try AssistantLiveConnection.body(offer: "bad") }
    }

    @Test func readsTheAnswerAndExplainsRefusals() throws {
        let sdp = "v=0\r\nm=audio 9\r\nm=video 9"
        let data = try JSONSerialization.data(withJSONObject: ["session": ["id": "live_1"], "transport": ["sdp": sdp]])
        #expect(try AssistantLiveConnection.answer(status: 201, data: data) == sdp)
        for (status, failure) in [(401, AssistantLiveConnection.Failure.key), (403, .access), (404, .access),
                                  (429, .limited), (307, .invalid), (500, .invalid)] {
            #expect(throws: failure) { try AssistantLiveConnection.answer(status: status, data: data) }
        }
        #expect(throws: AssistantLiveConnection.Failure.invalid) {
            try AssistantLiveConnection.answer(status: 201, data: Data("{}".utf8))
        }
    }
}
#endif
