#if DEBUG
import Foundation
import SwiftData
import UIKit

/// Exercises the real attachment store and transcript on a signed-out cloud simulator.
enum AssistantPhotoStorageFixture {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["OFJ_UI_TEST_MODE"] == "1"
            && ProcessInfo.processInfo.arguments.contains("-ofj-image-heavy-thread")
    }

    @discardableResult
    static func seed(in context: ModelContext, count: Int = 72) throws -> ChatThread {
        let thread = ChatThread(title: "Meal photo journal")
        context.insert(thread)
        let samples = (0..<3).compactMap { AssistantComposerDemo.sampleImage(index: $0).jpegData(compressionQuality: 0.94) }
        guard samples.count == 3 else { throw AssistantPhotoError.invalid }
        for index in 0..<count {
            let date = Date(timeIntervalSince1970: 1_700_200_000 + Double(index * 3600))
            let message = ChatMessage(role: .user, text: "Meal photo \(index + 1)", timestamp: date)
            message.thread = thread
            message.transcriptOrdinal = Int64(index + 1)
            context.insert(message)
            let photo = ChatAttachment(data: samples[index % samples.count], mimeType: "image/jpeg", filename: "meal-\(index + 1).jpg")
            photo.createdAt = date
            photo.message = message
            context.insert(photo)
        }
        try context.save()
        return thread
    }

    static func verify(thread: ChatThread, context: ModelContext, store: AssistantPhotoStore) async {
        let photos = thread.safeMessages.flatMap(\.safeAttachments)
        let sourceBytes = photos.reduce(0) { $0 + $1.data.count }
        let summary: String
        do {
            try await store.synchronize()
            guard let oldest = photos.first, photos.count == 72,
                  photos.allSatisfy({ $0.photoOffloaded && $0.data.isEmpty }),
                  let reference = oldest.photoReference else { throw AssistantPhotoError.invalid }
            await store.cache.remove(oldest.id)
            guard await store.thumbnail(oldest) != nil else { throw AssistantPhotoError.invalid }
            let recovered = try await store.original(oldest)
            guard reference.verifies(recovered) else { throw AssistantPhotoError.invalid }
            let root = store.cache.root
            func size(_ folder: String) throws -> Int {
                let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent(folder), includingPropertiesForKeys: [.fileSizeKey])
                return try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
            }
            let thumbnails = try size("Thumbnails"), originals = try size("Photos")
            guard thumbnails <= 5_000_000, originals <= 3_000_000 else { throw AssistantPhotoError.invalid }
            summary = "72 photos verified · simulated iCloud\n\(sourceBytes.formatted()) original bytes offloaded. Thumbnails: \(thumbnails.formatted()) bytes. Downloaded photos: \(originals.formatted()) bytes. Oldest photo recovered after cache eviction."
        } catch { summary = "Storage check failed: \(error.localizedDescription)" }
        let result = ChatMessage(role: .model, text: summary)
        result.thread = thread
        result.transcriptOrdinal = 73
        context.insert(result)
        try? context.save()
    }

}

actor AssistantFixturePhotoRemote: AssistantPhotoRemote {
    private var records: [UUID: (Data, Data)] = [:]
    private(set) var originalReads = 0
    private var corruptReads = false
    func setCorruptReads(_ value: Bool) { corruptReads = value }
    private var offline = false
    func setOffline(_ value: Bool) { offline = value }
    func owner() throws -> String {
        if offline { throw AssistantPhotoError.unavailable }
        return "simulator-fixture"
    }
    func upload(_ bytes: Data, preview: Data, reference: AssistantPhotoReference) throws {
        _ = try owner()
        guard reference.verifies(bytes) else { throw AssistantPhotoError.invalid }
        records[reference.id] = (bytes, preview)
    }
    func fetch(_ reference: AssistantPhotoReference, preview: Bool) throws -> Data {
        _ = try owner()
        guard let record = records[reference.id] else { throw AssistantPhotoError.unavailable }
        if !preview {
            originalReads += 1
            if corruptReads { return Data([0]) }
        }
        return preview ? record.1 : record.0
    }
    func remove(_ reference: AssistantPhotoReference) throws {
        _ = try owner()
        records[reference.id] = nil
    }
}
#endif
