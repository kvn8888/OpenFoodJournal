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
    let iconStagingDirectory: URL?
    private let context: ModelContext
    private var worker: Task<Void, Never>?
    private var pass: Task<Void, Error>?
    private var needsPass = false

    init(context: ModelContext, cache: AssistantPhotoCache, remote: any AssistantPhotoRemote, iconStagingDirectory: URL? = nil) {
        self.iconStagingDirectory = iconStagingDirectory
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
        try await uploadPendingIcons()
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

    /// Stage locally before publishing the generation ID. A failed iCloud operation can
    /// retry on foreground without paying for a second generation or syncing inline bytes.
    func replaceIcon(on food: SavedFood, original: Data?) throws {
        var generation: UUID?
        if let original, let directory = iconStagingDirectory {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var staging = directory
            var options = URLResourceValues()
            options.isExcludedFromBackup = true
            try staging.setResourceValues(options)
            let id = UUID()
            let file = directory.appendingPathComponent(food.id.uuidString + "_" + id.uuidString)
            try original.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            generation = id
        }
        retireIcon(on: food)
        food.iconGenerationID = generation
        schedule()
    }

    func retireIcon(on food: SavedFood) {
        for reference in Set([food.iconReferenceData, food.pendingIconReferenceData].compactMap { $0 }) {
            context.insert(AssistantPhotoDeletion(referenceData: reference))
        }
        food.pendingIconReferenceData = nil
        food.iconReferenceData = nil
        food.iconGenerationID = nil
        schedule()
    }

    private func uploadPendingIcons() async throws {
        guard let directory = iconStagingDirectory,
              FileManager.default.fileExists(atPath: directory.path) else { return }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                options: [.skipsHiddenFiles])
        for file in files {
            let ids = file.lastPathComponent.split(separator: "_").compactMap { UUID(uuidString: String($0)) }
            guard ids.count == 2 else { continue }
            let foodID = ids[0], generation = ids[1]
            let query = FetchDescriptor<SavedFood>(predicate: #Predicate { $0.id == foodID })
            guard let food = try context.fetch(query).first, food.iconGenerationID == generation,
                  let thumbnail = food.generatedIconImageData else {
                try FileManager.default.removeItem(at: file)
                continue
            }
            let bytes = try Data(contentsOf: file)
            let owner = try await remote.owner()
            guard !food.isDeleted, food.modelContext != nil, food.iconGenerationID == generation else { continue }
            let intent = food.pendingIconReferenceData.flatMap { try? JSONDecoder().decode(AssistantPhotoReference.self, from: $0) }
            let ref = intent ?? food.iconReference ?? AssistantPhotoReference(id: generation, owner: owner,
                digest: Data(SHA256.hash(data: bytes)), count: bytes.count)
            guard ref.owner == owner, ref.verifies(bytes) else { continue }
            let referenceData = try JSONEncoder().encode(ref)
            food.pendingIconReferenceData = referenceData
            try context.save()
            try await remote.upload(bytes, preview: thumbnail, reference: ref)
            let receipt = try await remote.fetch(ref, preview: false)
            guard ref.verifies(receipt) else { throw AssistantPhotoError.invalid }
            if food.modelContext != nil, !food.isDeleted, food.iconGenerationID == generation {
                food.iconReferenceData = referenceData
                food.pendingIconReferenceData = nil
                try context.save()
                await cache.putPhoto(bytes, id: generation, date: food.generatedIconImageUpdatedAt ?? .now)
            } else {
                context.insert(AssistantPhotoDeletion(referenceData: referenceData))
                try context.save()
                schedule()
            }
            try FileManager.default.removeItem(at: file)
        }
    }

    func iconOriginal(for food: SavedFood) async throws -> Data {
        if let id = food.iconGenerationID, let directory = iconStagingDirectory {
            let file = directory.appendingPathComponent(food.id.uuidString + "_" + id.uuidString)
            if let data = try? Data(contentsOf: file) { return data }
        }
        guard let ref = food.iconReference else { throw AssistantPhotoError.unavailable }
        return try await original(ref, date: food.generatedIconImageUpdatedAt ?? .now)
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
