import SwiftData
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct LogFoodArtworkLayoutTests {
    private func png(_ width: Int, _ height: Int) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: CGFloat(width), height: CGFloat(height))
        return UIGraphicsImageRenderer(size: size, format: format).pngData { renderer in
            UIColor.green.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test func aspectFitUsesTheLongestPixelDimension() {
        for (width, height, expands) in [(160, 160, false), (311, 311, false), (312, 312, true),
                                        (100, 312, true), (512, 123, true), (64, 64, false)] {
            let pixels = LogFoodArtworkSource.pixelLength(png(width, height))
            #expect(pixels == CGFloat(max(width, height)))
            #expect(LogFoodArtworkLayout(inlinePixels: pixels).automatic == expands)
        }
        #expect(LogFoodArtworkSource.pixelLength(Data([1, 2, 3])) == 0)
        #expect(LogFoodArtworkSource.pixelLength(nil) == 0)
    }

    @Test func emojiPreferenceAndFallbackOnlyMeasureArtworkThatCanBeDisplayed() {
        let food = SavedFood(name: "Rice", calories: 100, protein: 2, carbs: 21, fat: 1)
        food.emoji = "🍚"
        food.generatedIconImageData = png(512, 512)
        food.iconGenerationID = UUID()
        let preferred = LogFoodArtworkSource(food: food, useGenerated: false)
        #expect(preferred.inline == nil && !preferred.hasOriginal)
        #expect(LogFoodArtworkSource.pixelLength(LogFoodArtworkSource(food: food, useGenerated: true).inline) == 512)
        food.emoji = nil
        #expect(LogFoodArtworkSource.pixelLength(LogFoodArtworkSource(food: food, useGenerated: false).inline) == 512)
        food.generatedIconImageData = nil
        food.iconGenerationID = nil
        let fallback = LogFoodArtworkSource(food: food, useGenerated: true)
        #expect(fallback.inline == nil && !fallback.hasOriginal)
    }

    @Test func lateOriginalsRespectEditingAndManualChoice() {
        var active = LogFoodArtworkLayout(inlinePixels: 160)
        active.resolve(pixels: 1024)
        #expect(active.automatic)
        active.manual = false
        #expect(!active.expanded(manualEnabled: true))
        #expect(active.expanded(manualEnabled: false))
        active.isLocked = true
        active.resolve(pixels: 0)
        #expect(active.automatic)
        var editing = LogFoodArtworkLayout(inlinePixels: 160, isEditing: true)
        editing.resolve(pixels: 1024)
        #expect(!editing.automatic)
    }

    #if DEBUG
    @Test func offlineStagedAndCachedOriginalsUseTheirActualPixels() async throws {
        let container = try ModelContainer(for: SavedFood.self, ChatThread.self, AssistantPhotoDeletion.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let food = SavedFood(name: "Rice", calories: 100, protein: 2, carbs: 21, fat: 1)
        food.generatedIconImageData = png(160, 160)
        context.insert(food)
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AssistantPhotoCache(root: root.appendingPathComponent("cache"))
        let remote = AssistantFixturePhotoRemote()
        let store = AssistantPhotoStore(context: context, cache: cache, remote: remote,
                                       iconStagingDirectory: root.appendingPathComponent("staging"))
        await remote.setOffline(true)
        try store.replaceIcon(on: food, original: png(512, 256))
        try context.save()
        let local = try await store.iconOriginal(for: food)
        #expect(LogFoodArtworkSource.pixelLength(local) == 512)
        await remote.setOffline(false)
        try await store.synchronize()
        let ref = try #require(food.iconReference)
        _ = try await store.iconOriginal(for: food)
        await remote.setOffline(true)
        let cached = try await store.iconOriginal(for: food)
        #expect(LogFoodArtworkSource.pixelLength(cached) == 512)
        await cache.remove(ref.id)
        await #expect(throws: AssistantPhotoError.self) { try await store.iconOriginal(for: food) }
        let inline = LogFoodArtworkSource(food: food, useGenerated: true)
        #expect(!LogFoodArtworkLayout(inlinePixels: LogFoodArtworkSource.pixelLength(inline.inline)).automatic)
    }
    #endif
}
