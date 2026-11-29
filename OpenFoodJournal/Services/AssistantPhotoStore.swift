import CryptoKit
import Foundation
import SwiftData

@Model
final class AssistantPhotoDeletion {
    var referenceData: Data = Data()
    init(referenceData: Data) { self.referenceData = referenceData }
}

/// All changes to mirrored rows use the owning context. The only disposable files live in Caches.
@MainActor
final class AssistantPhotoStore {
    let cache: AssistantPhotoCache
    let remote: any AssistantPhotoRemote
    private let context: ModelContext
    private var worker: Task<Void, Never>?
    private var pass: Task<Void, Error>?
    private var needsPass = false

    init(context: ModelContext, cache: AssistantPhotoCache, remote: any AssistantPhotoRemote) {
        self.context = context
        self.cache = cache
        self.remote = remote
    }

    func schedule() {
        needsPass = true
        guard worker == nil else { return }
        worker = Task {
            while needsPass {
                needsPass = false
                do { try await synchronize() } catch { break }
            }
            worker = nil
        }
    }

    func synchronize() async throws {
        if let pass { return try await pass.value }
        let task = Task { try await runPass() }
        pass = task
        defer { pass = nil }
        try await task.value
    }

    private func runPass() async throws {
        let pending = try context.fetch(FetchDescriptor<AssistantPhotoDeletion>())
        let deletionOwner = pending.isEmpty ? nil : try await remote.owner()
        for request in pending {
            if let ref = try? JSONDecoder().decode(AssistantPhotoReference.self, from: request.referenceData), ref.owner == deletionOwner {
                await cache.remove(ref.id)
                try await remote.remove(ref)
                context.delete(request)
                try context.save()
            }
        }
        var descriptor = FetchDescriptor<ChatAttachment>(
            predicate: #Predicate { !$0.photoOffloaded && $0.mimeType.starts(with: "image/") },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]
        )
        // Sorted identifier fetches require persisted rows in SwiftData.
        descriptor.includePendingChanges = false
        let ids = try context.fetchIdentifiers(descriptor)
        guard !ids.isEmpty else { return }
        let owner = try await remote.owner()
        for id in ids {
            try Task.checkCancellation()
            // Other tasks can delete a pending row during the preceding upload.
            // Fetch for existence; model(for:) can return a fault for a deleted ID.
            let row = FetchDescriptor<ChatAttachment>(predicate: #Predicate { $0.persistentModelID == id })
            guard let attachment = try context.fetch(row).first, !attachment.photoOffloaded,
                  !attachment.data.isEmpty else { continue }
            let bytes = attachment.data
            let ref = attachment.photoReference ?? AssistantPhotoReference(
                id: attachment.id, owner: owner, digest: Data(SHA256.hash(data: bytes)), count: bytes.count
            )
            guard ref.owner == owner, ref.verifies(bytes) else { continue }
            let date = attachment.createdAt
            guard let preview = await cache.putThumbnail(bytes, id: ref.id, date: date),
                  attachment.modelContext != nil, !attachment.isDeleted else { continue }
            // Persist upload intent before I/O so an edit/deletion can retire even an in-flight record.
            attachment.photoReferenceData = try JSONEncoder().encode(ref)
            try context.save()
            try await remote.upload(bytes, preview: preview, reference: ref)
            let receipt = try await remote.fetch(ref, preview: false)
            guard ref.verifies(receipt) else { throw AssistantPhotoError.invalid }
            // A concurrent device may already have cleared the mirrored bytes.
            // Only an explicit deletion should retire the verified cloud asset.
            guard attachment.modelContext != nil, !attachment.isDeleted,
                  attachment.photoReference == ref, attachment.data == bytes else { continue }
            attachment.data = Data()
            attachment.photoOffloaded = true
            do { try context.save() } catch {
                attachment.data = bytes
                attachment.photoOffloaded = false
                throw error
            }
            await cache.putPhoto(bytes, id: ref.id, date: date)
        }
    }

    func queueDeletion(_ attachments: [ChatAttachment]) {
        for attachment in attachments where attachment.isImage {
            let id = attachment.id
            Task { await cache.remove(id) }
            if let bytes = attachment.photoReferenceData {
                context.insert(AssistantPhotoDeletion(referenceData: bytes))
            }
        }
    }

    func thumbnail(_ attachment: ChatAttachment) async -> Data? {
        let id = attachment.id, date = attachment.createdAt
        if let hit = await cache.cached(id, thumbnail: true) { return hit }
        guard attachment.modelContext != nil, !attachment.isDeleted else { return nil }
        let data: Data
        if !attachment.data.isEmpty { data = attachment.data }
        else if let ref = attachment.photoReference {
            if let local = await cache.cached(id, thumbnail: false), ref.verifies(local) { data = local }
            else if let preview = try? await remote.fetch(ref, preview: true) { data = preview }
            else { return nil }
        } else { return nil }
        return await cache.putThumbnail(data, id: id, date: date)
    }

    func original(_ attachment: ChatAttachment) async throws -> Data {
        if !attachment.data.isEmpty { return attachment.data }
        guard let ref = attachment.photoReference else { throw AssistantPhotoError.unavailable }
        return try await original(ref, date: attachment.createdAt)
    }

    func original(_ ref: AssistantPhotoReference, date: Date) async throws -> Data {
        if let cached = await cache.cached(ref.id, thumbnail: false), ref.verifies(cached) { return cached }
        let bytes = try await remote.fetch(ref, preview: false)
        guard ref.verifies(bytes) else { throw AssistantPhotoError.invalid }
        await cache.putPhoto(bytes, id: ref.id, date: date)
        return bytes
    }
}
