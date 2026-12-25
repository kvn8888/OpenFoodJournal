#if DEBUG || PREVIEW
import Foundation

/// Only the relay credential goes on this device. Never use the Assistant provider key.
nonisolated struct AssistantLiveRelay: Sendable {
    let endpoint: URL
    private let token: String

    init?(domain: String, token: String) {
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        guard domain.count <= 253, labels.count >= 2,
              labels.allSatisfy({ label in
                  (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                    && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
              }), labels.last?.allSatisfy({ $0.isLetter }) == true,
              token.hasPrefix("ofj_live_"), (43...100).contains(token.dropFirst(9).count),
              token.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
              let url = URL(string: "https://" + domain.lowercased() + "/session"),
              (try? ChatURLSecurityPolicy.validateStructure(url)) != nil else { return nil }
        endpoint = url
        self.token = token
    }

    @MainActor static func account(_ owner: String) -> String {
        let scope = (Bundle.main.bundleIdentifier ?? "") + "|" + owner
        return "live.pair." + ChatService.sha256(Data(scope.utf8))
    }

    @MainActor static func load(_ account: String) -> Self? {
        guard let stored = KeychainService.load(for: account) else { return nil }
        let parts = stored.components(separatedBy: "\n")
        guard parts.count == 2 else { return nil }
        return Self(domain: parts[0], token: parts[1])
    }

    @MainActor func save(_ account: String) -> Bool {
        guard let host = endpoint.host else { return false }
        return KeychainService.save(host + "\n" + token, for: account, deviceOnly: true)
    }

    enum Failure: LocalizedError {
        case pairing, entitlement, limited, invalid

        var errorDescription: String? {
            switch self {
            case .pairing: "Pairing refused. Check your relay token."
            case .entitlement: "Check your relay’s OpenAI project key and GPT Live 1.2 write access."
            case .limited: "Live limit reached. Check project quota or try again later."
            case .invalid: "No valid Live answer. Check the relay and network before retrying."
            }
        }
    }

    static func answer(status: Int, mime: String?, data: Data) throws -> String {
        switch status {
        case 401: throw Failure.pairing
        case 403: throw Failure.entitlement
        case 429: throw Failure.limited
        case 201:
            guard mime == "application/sdp", data.count <= 65536,
                  let sdp = String(data: data, encoding: .utf8), sdp.hasPrefix("v=0"),
                  sdp.contains("m=audio "), sdp.contains("m=video ") else { throw Failure.invalid }
            return sdp
        default: throw Failure.invalid
        }
    }

    @concurrent func exchange(_ offer: String) async throws -> String {
        guard offer.utf8.count <= 65536, offer.contains("H264/"),
              try !ChatURLSecurityPolicy.validatedAddresses(for: endpoint, resolver: SystemChatHostResolver()).isEmpty
        else { throw Failure.invalid }
        try Task.checkCancellation()
        var request = URLRequest(url: endpoint, timeoutInterval: 22)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(offer.utf8)
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: NoRedirects())
        guard let http = response as? HTTPURLResponse else { throw Failure.invalid }
        var data = Data()
        if http.statusCode == 201 {
            for try await byte in bytes {
                guard data.count < 65536 else { throw Failure.invalid }
                data.append(byte)
            }
        }
        return try Self.answer(status: http.statusCode, mime: http.mimeType, data: data)
    }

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
