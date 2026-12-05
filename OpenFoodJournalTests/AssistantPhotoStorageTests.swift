#if DEBUG
import Foundation
import SwiftData
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct AssistantPhotoStorageTests {
    @Test func generatedIconRetainsItsOriginalAcrossEvictionReplacementAndDeletion() async throws {
        let container = try ModelContainer(for: SavedFood.self, ChatThread.self, AssistantPhotoDeletion.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let food = SavedFood(name: "Milk", calories: 240, protein: 10, carbs: 32, fat: 8)
        context.insert(food)
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AssistantPhotoCache(root: root.appendingPathComponent("cache"))
        let remote = AssistantFixturePhotoRemote()
        let store = AssistantPhotoStore(context: context, cache: cache, remote: remote,
                                       iconStagingDirectory: root.appendingPathComponent("pending"))
        let png = try #require(AssistantComposerDemo.sampleImage(index: 0).pngData())
        let generated = ScanService.storedFoodIconPayload(from: .init(data: png, mimeType: "image/png"),
                                                         semanticMaskData: png)
        food.generatedIconImageData = generated.data
        let original = try #require(generated.originalPNG)
        #expect(original == png)
        let thumb = try #require(UIImage(data: generated.data)?.cgImage)
        #expect(max(thumb.width, thumb.height) <= 160)
        try store.replaceIcon(on: food, original: original)
        try context.save()
        try await store.synchronize()
        let first = try #require(food.iconReference)
        #expect(first.verifies(original))
        await cache.remove(first.id)
        #expect(try await store.iconOriginal(for: food) == original)
        try store.replaceIcon(on: food, original: original)
        try context.save()
        try await store.synchronize()
        let second = try #require(food.iconReference)
        #expect(second.id != first.id)
        await #expect(throws: AssistantPhotoError.self) { try await remote.fetch(first, preview: false) }
        let nutrition = NutritionStore(modelContext: context)
        nutrition.iconStore = store
        nutrition.delete(food)
        try await store.synchronize()
        await #expect(throws: AssistantPhotoError.self) { try await remote.fetch(second, preview: false) }
        #expect(try context.fetchCount(FetchDescriptor<AssistantPhotoDeletion>()) == 0)
    }

    @Test func imageHeavyThreadSurvivesEvictionAndOfflineEdits() async throws {
        let container = try ModelContainer(for: ChatThread.self, AssistantPhotoDeletion.self,
                                           configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let thread = try AssistantPhotoStorageFixture.seed(in: context)
        let photos = thread.safeMessages.flatMap(\.safeAttachments)
        #expect(photos.count == 72)
        let oldest = try #require(photos.first)
        let newest = try #require(photos.last)
        let bytes = oldest.data
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AssistantPhotoCache(root: root)
        let remote = AssistantFixturePhotoRemote()
        let store = AssistantPhotoStore(context: context, cache: cache, remote: remote)
        await remote.setOffline(true)
        await #expect(throws: AssistantPhotoError.self) { try await store.synchronize() }
        #expect(photos.allSatisfy { !$0.data.isEmpty && !$0.photoOffloaded })
        await remote.setOffline(false)
        await remote.setCorruptReads(true)
        await #expect(throws: AssistantPhotoError.self) { try await store.synchronize() }
        #expect(photos.allSatisfy { !$0.data.isEmpty && !$0.photoOffloaded })
        await remote.setCorruptReads(false)
        try await store.synchronize()
        #expect(photos.allSatisfy { $0.data.isEmpty && $0.photoOffloaded })
        let previews = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Thumbnails"), includingPropertiesForKeys: [.fileSizeKey])
        #expect(Set(previews.map(\.pathExtension)) == ["large", "medium", "small"])
        #expect(try previews.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) } <= 5_000_000)
        let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Photos"), includingPropertiesForKeys: [.fileSizeKey])
        #expect(try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) } <= 3_000_000)
        #expect(await cache.cached(newest.id, thumbnail: false) != nil)
        await cache.remove(oldest.id)
        #expect(await store.thumbnail(oldest) != nil)
        #expect(await remote.originalReads == photos.count + 1)
        await remote.setOffline(true)
        await #expect(throws: AssistantPhotoError.self) { try await store.original(oldest) }
        await remote.setOffline(false)
        #expect(try await store.original(oldest) == bytes)

        let reference = try #require(oldest.photoReference)
        store.queueDeletion([oldest])
        context.delete(oldest)
        try context.save()
        await remote.setOffline(true)
        await #expect(throws: AssistantPhotoError.self) { try await store.synchronize() }
        #expect(try context.fetchCount(FetchDescriptor<AssistantPhotoDeletion>()) == 1)
        await remote.setOffline(false)
        try await store.synchronize()
        #expect(try context.fetchCount(FetchDescriptor<AssistantPhotoDeletion>()) == 0)
        await #expect(throws: AssistantPhotoError.self) { try await remote.fetch(reference, preview: false) }
    }

    @Test func providerReplayDownloadsOriginalAfterEviction() async throws {
        let harness = try ChatTestHarness()
        let thread = try AssistantPhotoStorageFixture.seed(in: harness.context, count: 1)
        let photo = try #require(thread.safeMessages.first?.safeAttachments.first)
        let bytes = photo.data
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AssistantPhotoCache(root: root)
        let remote = AssistantFixturePhotoRemote()
        let store = AssistantPhotoStore(context: harness.context, cache: cache, remote: remote)
        harness.service.photoStore = store
        try await store.synchronize()
        await cache.remove(photo.id)
        harness.proxy.enqueue(ChatModelTurn(text: "I can see the meal."))
        await harness.service.send("Look at the meal again", in: thread)
        let request = try #require(harness.proxy.turns.first?.request)
        let expected = ChatModelAttachment(data: bytes, mimeType: photo.mimeType, filename: photo.filename)
        #expect(request.messages.flatMap(\.parts).contains(.attachment(expected)))
        #expect(photo.data.isEmpty)
    }

    @Test func tightThumbnailBudgetEvictsOldestAcrossRelaunch() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let data = try #require(AssistantComposerDemo.sampleImage(index: 1).jpegData(compressionQuality: 0.85))
        let encoded = try #require(AssistantPhotoCache.jpeg(data, pixels: 720, quality: 0.79))
        let budget = encoded.count * 2
        let cache = AssistantPhotoCache(root: root, thumbnailBudget: budget)
        let ids = (0..<4).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            _ = await cache.putThumbnail(data, id: id, date: Date(timeIntervalSince1970: Double(index)))
        }
        let reopened = AssistantPhotoCache(root: root, thumbnailBudget: budget)
        for id in ids.prefix(2) { #expect(await reopened.cached(id, thumbnail: true) == nil) }
        for id in ids.suffix(2) { #expect(await reopened.cached(id, thumbnail: true) != nil) }
    }
}
#endif
