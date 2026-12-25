#if DEBUG
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct AssistantLiveRelayTests {
    @Test func pairingRequiresDedicatedCredentialAndPlainDomain() throws {
        let token = "ofj_live_" + String(repeating: "a", count: 43)
        let relay = try #require(AssistantLiveRelay(domain: "Voice.Example.com", token: token))
        #expect(relay.endpoint.absoluteString == "https://voice.example.com/session")
        #expect(AssistantLiveRelay.account("A") != AssistantLiveRelay.account("B"))
        #expect(AssistantLiveRelay(domain: "voice.example.com", token: "sk-proj-" + token) == nil)
        #expect(AssistantLiveRelay(domain: "voice.example.com", token: token + "\r\n") == nil)
        for domain in ["127.0.0.1", "host.local", "https://foo.com", "a@foo.com", "foo.com:8080",
                       "foo.com/x", "foo.com?y", "a..com", "localhost", "foo.com#fragment"] {
            #expect(AssistantLiveRelay(domain: domain, token: token) == nil)
        }
    }

    @Test func onlyAcceptsCreatedSDPWithoutRedirectOrFallback() throws {
        let sdp = "v=0\r\nm=audio 9\r\nm=video 9"
        let data = Data(sdp.utf8)
        #expect(try AssistantLiveRelay.answer(status: 201, mime: "application/sdp", data: data) == sdp)
        for status in [200, 302, 307, 401, 403, 429, 500] {
            #expect(throws: AssistantLiveRelay.Failure.self) {
                try AssistantLiveRelay.answer(status: status, mime: "application/sdp", data: data)
            }
        }
        #expect(throws: AssistantLiveRelay.Failure.self) {
            try AssistantLiveRelay.answer(status: 201, mime: "text/html", data: data)
        }
        #expect(throws: AssistantLiveRelay.Failure.self) {
            try AssistantLiveRelay.answer(status: 201, mime: "application/sdp", data: Data())
        }
    }
}
#endif
