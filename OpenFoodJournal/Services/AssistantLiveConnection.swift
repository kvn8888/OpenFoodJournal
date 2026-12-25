#if DEBUG || PREVIEW
import Foundation

/// Starts a Live call with the user's own OpenAI key, the same one Assistant
/// chat and food images already use. Voice and video then travel directly
/// between this device and OpenAI. The key never enters the web view.
nonisolated struct AssistantLiveConnection: Sendable {
    static let endpoint = URL(string: "https://api.openai.com/v1/live/sessions")!
    static let maximumDescriptionBytes = 65_536

    private let key: String

    init?(key: String?) {
        let trimmed = (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && !$0.isWhitespace && !$0.isNewline }) else { return nil }
        self.key = trimmed
    }

    @MainActor static func saved() -> Self? { Self(key: KeychainService.openAIAPIKey) }

    enum Failure: LocalizedError, Equatable {
        case key, access, limited, invalid

        var errorDescription: String? {
            switch self {
            case .key: "OpenAI didn’t accept your saved key. Check it in Settings."
            case .access: "Your OpenAI project can’t use GPT Live yet. Check its model access."
            case .limited: "OpenAI’s limit was reached. Check your quota or try again later."
            case .invalid: "OpenAI didn’t start the call. Try again."
            }
        }
    }

    private struct Request: Encodable {
        struct Session: Encodable {
            struct Delegation: Encodable { let type = "client" }
            let model = "gpt-live-1.2"
            let store = false
            let delegation = Delegation()
            let instructions = """
            Help inspect food from several angles. Ask for labels when unclear. Never invent nutrient values. \
            Delegate all requests involving the journal, saved foods, preferences, research or containers. \
            The user reviews each request in chat. Never say a change occurred before the app reports a result.
            """
        }
        struct Transport: Encodable {
            let type = "webrtc"
            let sdp: String
        }
        let session = Session()
        let transport: Transport
    }

    private struct Created: Decodable {
        struct Session: Decodable { let id: String }
        struct Transport: Decodable { let sdp: String }
        let session: Session
        let transport: Transport
    }

    static func body(offer: String) throws -> Data {
        guard offer.utf8.count <= maximumDescriptionBytes, offer.hasPrefix("v=0"),
              offer.contains("m=audio "), offer.contains("m=video "), offer.contains("H264/")
        else { throw Failure.invalid }
        return try JSONEncoder().encode(Request(transport: .init(sdp: offer)))
    }

    static func answer(status: Int, data: Data) throws -> String {
        switch status {
        case 201: break
        case 401: throw Failure.key
        case 403, 404: throw Failure.access
        case 429: throw Failure.limited
        default: throw Failure.invalid
        }
        guard data.count <= maximumDescriptionBytes * 2,
              let created = try? JSONDecoder().decode(Created.self, from: data),
              !created.session.id.isEmpty, created.transport.sdp.hasPrefix("v=0"),
              created.transport.sdp.contains("m=audio ") else { throw Failure.invalid }
        return created.transport.sdp
    }

    @concurrent func exchange(_ offer: String) async throws -> String {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 22)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try Self.body(offer: offer)
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (data, response) = try await session.data(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
        return try Self.answer(status: http.statusCode, data: data)
    }

    /// The key must never follow a redirect to another host.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                    willPerformHTTPRedirection response: HTTPURLResponse,
                                    newRequest request: URLRequest,
                                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
#endif
