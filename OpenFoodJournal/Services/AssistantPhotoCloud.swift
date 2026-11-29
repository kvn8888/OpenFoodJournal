import CloudKit
import CryptoKit
import Foundation

nonisolated struct AssistantPhotoReference: Codable, Sendable, Equatable {
    let id: UUID
    let owner: String
    let digest: Data
    let count: Int

    func verifies(_ bytes: Data) -> Bool {
        bytes.count == count && Data(SHA256.hash(data: bytes)) == digest
    }
}

nonisolated enum AssistantPhotoError: LocalizedError {
    case unavailable, invalid
    var errorDescription: String? {
        switch self {
        case .unavailable: "This photo is in iCloud. Check your connection and iCloud account, then try again."
        case .invalid: "The downloaded photo could not be verified. Try again."
        }
    }
}

protocol AssistantPhotoRemote: Actor {
    func owner() async throws -> String
    func upload(_ bytes: Data, preview: Data, reference: AssistantPhotoReference) async throws
    func fetch(_ reference: AssistantPhotoReference, preview: Bool) async throws -> Data
    func remove(_ reference: AssistantPhotoReference) async throws
}

/// This app-owned record uses the private default zone, separate from SwiftData's mirror.
actor AssistantPhotoCloud: AssistantPhotoRemote {
    let container: CKContainer
    init(identifier: String) { container = CKContainer(identifier: identifier) }
    func owner() async throws -> String { try await container.userRecordID().recordName }

    private func recordID(_ ref: AssistantPhotoReference) -> CKRecord.ID {
        CKRecord.ID(recordName: "assistant-photo-" + ref.id.uuidString)
    }

    func upload(_ bytes: Data, preview: Data, reference: AssistantPhotoReference) async throws {
        guard try await owner() == reference.owner else { throw AssistantPhotoError.unavailable }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        let record = CKRecord(recordType: "OFJAssistantPhoto", recordID: recordID(reference))
        record["photo"] = CKAsset(fileURL: url)
        record["preview"] = preview as NSData
        do { _ = try await container.privateCloudDatabase.save(record) }
        catch let error as CKError where error.code == .serverRecordChanged {
            // Another device or an interrupted upload may have saved this immutable ID.
        }
    }

    func fetch(_ reference: AssistantPhotoReference, preview: Bool) async throws -> Data {
        guard try await owner() == reference.owner else { throw AssistantPhotoError.unavailable }
        let id = recordID(reference)
        let key = preview ? "preview" : "photo"
        let records = try await container.privateCloudDatabase.records(for: [id], desiredKeys: [key])
        guard let result = records[id] else { throw AssistantPhotoError.unavailable }
        let record = try result.get()
        if preview, let data = record[key] as? Data { return data }
        guard let url = (record[key] as? CKAsset)?.fileURL else { throw AssistantPhotoError.unavailable }
        let bytes = try Data(contentsOf: url)
        guard reference.verifies(bytes) else { throw AssistantPhotoError.invalid }
        return bytes
    }

    func remove(_ reference: AssistantPhotoReference) async throws {
        guard try await owner() == reference.owner else { throw AssistantPhotoError.unavailable }
        do { _ = try await container.privateCloudDatabase.deleteRecord(withID: recordID(reference)) }
        catch let error as CKError where error.code == .unknownItem { }
    }
}
