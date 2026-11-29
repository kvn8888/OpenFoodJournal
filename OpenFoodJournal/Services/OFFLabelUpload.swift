import Foundation

/// A package photo for a verified retail barcode. No journal model enters the upload path.
enum OFFLabelUpload {
    enum Failure: LocalizedError {
        case invalid, signIn, rejected, unconfirmed

        var errorDescription: String? {
            switch self {
            case .invalid: "Choose a label photo and enter your Open Food Facts login."
            case .signIn: "Check your Open Food Facts username and password."
            case .rejected: "Open Food Facts didn’t accept this photo."
            case .unconfirmed: "Upload unconfirmed. Check your connection before trying again."
            }
        }
    }

    static func isGTIN(_ code: String) -> Bool {
        let digits = Array(code.utf8)
        guard [8, 12, 13, 14].contains(digits.count), digits.allSatisfy({ (48...57).contains($0) }),
              digits.contains(where: { $0 != 48 }) else { return false }
        return digits.reversed().enumerated().reduce(0) {
            $0 + Int($1.element - 48) * ($1.offset.isMultiple(of: 2) ? 1 : 3)
        }.isMultiple(of: 10)
    }

    static func request(code: String, jpeg: Data, username: String, password: String, staging: Bool) throws -> URLRequest {
        guard isGTIN(code), !jpeg.isEmpty, !username.isEmpty, !password.isEmpty else { throw Failure.invalid }
        let host = staging ? "world.openfoodfacts.net" : "world.openfoodfacts.org"
        var request = URLRequest(url: URL(string: "https://\(host)/cgi/product_image_upload.pl")!)
        request.httpMethod = "POST"
        let boundary = UUID().uuidString
        request.setValue(OpenFoodFactsService.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        // OFF documents a separate public HTTP Basic gate for its staging site.
        if staging { request.setValue("Basic " + Data("off:off".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization") }
        var body = Data()
        for (key, value) in [("code", code), ("user_id", username), ("password", password), ("imagefield", "nutrition")] {
            body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(key)\"\r\n\r\n\(value)\r\n".utf8)
        }
        body.append(contentsOf: "--\(boundary)\r\nContent-Disposition: form-data; name=\"imgupload_nutrition\"; filename=\"label.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8)
        body.append(jpeg)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)
        request.httpBody = body
        return request
    }

    static func confirm(_ data: Data, status: Int, code: String) throws {
        if status == 401 || status == 403 { throw Failure.signIn }
        guard (200..<300).contains(status),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Failure.unconfirmed }
        guard json["status"] as? String == "status ok" else { throw Failure.rejected }
        let imageID = (json["imgid"] as? Int) ?? Int(json["imgid"] as? String ?? "")
        guard let imageID, imageID > 0, let returnedCode = json["code"] as? String,
              returnedCode.drop(while: { $0 == "0" }) == code.drop(while: { $0 == "0" }) else { throw Failure.unconfirmed }
    }

    @MainActor
    static func send(code: String, jpeg: Data, username: String, password: String) async throws {
        let request = try request(code: code, jpeg: jpeg, username: username, password: password,
                                  staging: OFJBuildEnvironment.current != .release)
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        try confirm(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0, code: code)
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: "off.contributionSuccessCount") + 1, forKey: "off.contributionSuccessCount")
        defaults.set(Date.now.timeIntervalSince1970, forKey: "off.lastContributionAt")
    }

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }
}
