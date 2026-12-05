import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import OpenFoodJournal

@MainActor
struct JournalAppearanceTests {
    private func food(image: Bool = true) -> SavedFood {
        let food = SavedFood(name: "Same food name", calories: 100, protein: 5, carbs: 10, fat: 3)
        food.generatedIconImageData = image ? Data([1, 2, 3]) : nil
        return food
    }

    @Test func pillAndImageGeometryMatchesPlayground() {
        #expect(OFJLayout.journalMacroDiameter == 40)
        #expect(OFJLayout.journalMacroOverlap == 5)
        #expect(OFJLayout.journalMacroPillWidth == 3 * OFJLayout.journalMacroDiameter - 2 * OFJLayout.journalMacroOverlap)
        #expect(FoodIconMetrics.imageSize == 51)
        #expect(FoodIconMetrics.columnWidth == 58)
        #expect(OFJLayout.journalNutrientRingStroke == 4.3)
        #expect(OFJLayout.journalGradientLocations == [0, 0.25, 1])
        #expect(OFJLayout.journalGradientEndRadius == 800)
    }

    @Test func neutralPaletteIsNotTheRGBExperiment() {
        let env = EnvironmentValues()
        let protein = OFJColor.journalProtein.resolve(in: env)
        let carbs = OFJColor.journalCarbohydrates.resolve(in: env)
        let fat = OFJColor.journalFat.resolve(in: env)
        #expect(abs(protein.red - 0.54) < 0.001)
        #expect(abs(protein.green - 0.58) < 0.001)
        #expect(abs(carbs.red - 0.26) < 0.001)
        #expect(abs(carbs.green - 0.80) < 0.001)
        #expect(abs(fat.red - 1) < 0.001)
        #expect(abs(fat.green - 0.75) < 0.001)
    }

    @Test func gradientsUseModeSpecificStrengths() {
        let cases: [(OFJColor.JournalCalorieState, [Float], [Float])] = [
            (.belowGoal, [0.13, 0.08, 0], [0.20, 0.20, 0]),
            (.approachingGoal, [0.13, 0.08, 0], [0.20, 0.20, 0]),
            (.goalMet, [0.14, 0.05, 0], [0.20, 0.10, 0]),
            (.overGoal, [0.15, 0.10, 0], [0.20, 0.15, 0])
        ]
        for (state, light, dark) in cases {
            for (scheme, expected) in [(ColorScheme.light, light), (.dark, dark)] {
                let actual = state.backgroundGradientColors(for: scheme).map { $0.resolve(in: EnvironmentValues()).opacity }
                #expect(actual.count == expected.count)
                for (a, e) in zip(actual, expected) { #expect(abs(a - e) < 0.001) }
            }
        }
    }

    @Test func gradientLinkLeavesCalendarRingsIndependent() {
        var palette = JournalPalette()
        palette.set(.inner, for: .belowGoal, to: 0xA040DB)
        palette.set(.ring, for: .approachingGoal, to: 0x148CDA)
        #expect(palette.value(.inner, for: .approachingGoal) == 0xA040DB)
        #expect(palette.value(.ring, for: .belowGoal) == nil)
        palette.setLinkNear(false)
        palette.set(.inner, for: .belowGoal, to: 0x555555)
        #expect(palette.value(.inner, for: .approachingGoal) == 0xA040DB)
        palette.setLinkNear(true)
        #expect(palette.value(.inner, for: .approachingGoal) == 0x555555)
        #expect(palette.value(.ring, for: .approachingGoal) == 0x148CDA)
        #expect(JournalPalette.read(palette.encoded) == palette)
        #expect(JournalPalette.read(Data([255])) == JournalPalette())
    }

    @Test func zeroStrengthHidesGradientAndPreservesCustomRing() throws {
        var palette = JournalPalette()
        palette.strength = 0
        palette.set(.ring, for: .goalMet, to: 0x123456)
        for scheme in [ColorScheme.light, .dark] {
            let stops = OFJColor.JournalCalorieState.goalMet.backgroundGradientColors(for: scheme, palette: palette)
            #expect(stops.allSatisfy { $0.resolve(in: EnvironmentValues()).opacity == 0 })
        }
        let record = AppSettingsRecord(useProModel: false, journalPalette: palette, offContributeEnabled: false)
        let saved = try JSONDecoder().decode(AppSettingsRecord.self, from: JSONEncoder().encode(record))
        #expect(saved.journalPalette == palette)
        let legacy = try JSONDecoder().decode(AppSettingsRecord.self, from: Data("{}".utf8))
        #expect(legacy.journalPalette == nil)
    }

    @Test func neutralGradientPresetsAreUniformAndPreserveRingPreferences() throws {
        var custom = JournalPalette()
        custom.setLinkNear(false)
        custom.set(.ring, for: .approachingGoal, to: 0x148CDA)
        custom.strength = 70
        for preset in [JournalGradientPreset.mint, .ocean, .lavender] {
            let palette = preset.applying(to: custom)
            #expect(JournalGradientPreset.selected(in: palette) == preset)
            #expect(!palette.linkNear)
            #expect(palette.strength == 70)
            #expect(palette.value(.ring, for: .approachingGoal) == 0x148CDA)
            for scheme in [ColorScheme.light, .dark] {
                let states = OFJColor.JournalCalorieState.allCases
                let baseline = states[0].backgroundGradientColors(for: scheme, palette: palette)
                    .map { $0.resolve(in: EnvironmentValues()) }
                for state in states.dropFirst() {
                    let resolved = state.backgroundGradientColors(for: scheme, palette: palette)
                        .map { $0.resolve(in: EnvironmentValues()) }
                    #expect(resolved.count == baseline.count)
                    for (actual, expected) in zip(resolved, baseline) {
                        #expect(actual.red == expected.red)
                        #expect(actual.green == expected.green)
                        #expect(actual.blue == expected.blue)
                        #expect(actual.opacity == expected.opacity)
                    }
                }
            }
            let settings = AppSettingsRecord(useProModel: false, journalPalette: palette, offContributeEnabled: false)
            let decoded = try JSONDecoder().decode(AppSettingsRecord.self, from: JSONEncoder().encode(settings))
            #expect(decoded.journalPalette == palette)
        }
    }

    @Test func offRetainsCustomColorsAndExplicitReplacementPreservesOtherSettings() {
        var custom = JournalPalette()
        custom.set(.inner, for: .belowGoal, to: 0x123456)
        custom.set(.ring, for: .goalMet, to: 0x445566)
        #expect(JournalGradientPreset.selected(in: custom) == nil)
        #expect(JournalGradientPreset.mint.replacesCustomGradient(in: custom))
        #expect(!JournalGradientPreset.off.replacesCustomGradient(in: custom))
        let off = JournalGradientPreset.off.applying(to: custom)
        #expect(JournalGradientPreset.selected(in: off) == .off)
        #expect(off.value(.inner, for: .belowGoal) == 0x123456)
        #expect(off.value(.ring, for: .goalMet) == 0x445566)
        #expect(JournalGradientPreset.appDefault.replacesCustomGradient(in: off))
        let restored = JournalGradientPreset.appDefault.applying(to: off)
        #expect(JournalGradientPreset.selected(in: restored) == .appDefault)
        #expect(restored.strength == 100)
        #expect(restored.value(.inner, for: .belowGoal) == nil)
        #expect(restored.value(.ring, for: .goalMet) == 0x445566)
        #expect(JournalGradientPreset.selected(in: JournalPalette.read(Data([255]))) == .appDefault)
    }

    @Test func weightLossGradientUsesExactGoalBoundaryAndKeepsRingOverrides() {
        var original = JournalPalette()
        original.strength = 80
        original.set(.ring, for: .goalMet, to: 0x123456)
        let weightLoss = JournalGradientPreset.weightLoss.applying(to: original)
        #expect(JournalGradientPreset.selected(in: weightLoss) == .weightLoss)
        #expect(!JournalGradientPreset.usesUniformGlow(weightLoss))
        #expect(weightLoss.strength == 80)
        #expect(weightLoss.value(.ring, for: .goalMet) == 0x123456)
        #expect(weightLoss.value(.inner, for: .belowGoal) == 0x55C982)
        #expect(weightLoss.value(.inner, for: .approachingGoal) == 0x55C982)
        #expect(weightLoss.value(.inner, for: .goalMet) == 0xBEC3CB)
        #expect(weightLoss.value(.inner, for: .overGoal) == 0xE78285)
        #expect(JournalGradientPreset.backgroundState(for: 0.99, palette: weightLoss) == .belowGoal)
        #expect(JournalGradientPreset.backgroundState(for: 1, palette: weightLoss) == .goalMet)
        #expect(JournalGradientPreset.backgroundState(for: 1.01, palette: weightLoss) == .overGoal)
        #expect(JournalGradientPreset.backgroundState(for: 1.01, palette: original) == .goalMet)
        #expect(JournalPalette.read(weightLoss.encoded) == weightLoss)
    }

    @Test func imagePreferenceRoundTripsAndLegacyBackupsDefaultOn() throws {
        let old = try JSONDecoder().decode(AppSettingsRecord.self, from: Data("{}".utf8))
        #expect(old.showJournalFoodImages)
        #expect(old.useGeneratedFoodIconImages)
        #expect(old.foodIconImageProvider == FoodIconImageProvider.automaticSelection)
        let settings = AppSettingsRecord(useProModel: false, useGeneratedFoodIconImages: false, showJournalFoodImages: false, offContributeEnabled: false)
        let decoded = try JSONDecoder().decode(AppSettingsRecord.self, from: JSONEncoder().encode(settings))
        #expect(!decoded.showJournalFoodImages)
        #expect(!decoded.useGeneratedFoodIconImages)
    }

    @Test func imagePreferencePersistsWithoutEnablingGeneration() throws {
        let suite = "JournalAppearanceTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(JournalAppearanceSettings.showFoodImages(in: defaults))
        defaults.set(false, forKey: JournalAppearanceSettings.showFoodImagesKey)
        #expect(!JournalAppearanceSettings.showFoodImages(in: defaults))
        defaults.set(true, forKey: JournalAppearanceSettings.showFoodImagesKey)
        #expect(JournalAppearanceSettings.showFoodImages(in: defaults))
        #expect(!defaults.bool(forKey: FoodBankEmojiSettings.autoGenerateKey))
        #expect(!defaults.bool(forKey: FoodBankEmojiSettings.useGeneratedIconImagesKey))
    }

    @Test func linkedFoodWinsAndArchivedImagesRemainAvailable() {
        let entryID = UUID()
        let linked = food()
        linked.archivedAt = .now
        let snapshot = food()
        snapshot.sourceJournalEntryID = entryID
        let unrelated = food()
        #expect(JournalFoodImageLookup.food(in: [unrelated, snapshot, linked], entryID: entryID, savedFoodID: linked.id)?.id == linked.id)
        #expect(JournalFoodImageLookup.food(in: [unrelated, snapshot], entryID: entryID, savedFoodID: linked.id)?.id == snapshot.id)
    }

    @Test func missingImagesNeverGuessByFoodName() {
        let entryID = UUID()
        let unrelated = food()
        let empty = food(image: false)
        empty.sourceJournalEntryID = entryID
        #expect(JournalFoodImageLookup.food(in: [unrelated, empty], entryID: entryID, savedFoodID: nil) == nil)
        #expect(JournalFoodImageLookup.food(in: [unrelated, empty], entryID: entryID, savedFoodID: empty.id) == nil)
    }

    @Test func newlySavedScanOrManualFoodRetainsImageProvenance() {
        let entry = NutritionEntry(name: "New scan", calories: 200, protein: 10, carbs: 20, fat: 5)
        let saved = SavedFood(from: entry)
        #expect(saved.sourceJournalEntryID == entry.id)
        #expect(entry.savedFoodID == nil)
        #expect(saved.calories == entry.calories)
        saved.generatedIconImageData = Data([1])
        #expect(JournalFoodImageLookup.food(in: [saved], entryID: entry.id, savedFoodID: nil)?.id == saved.id)
    }

    @Test func scopedPredicateAndNewImageDataAreVisibleWithoutReopening() throws {
        let container = try ModelContainer(for: SavedFood.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = container.mainContext
        let entryID = UUID()
        let linked = food(image: false)
        let snapshot = food()
        snapshot.sourceJournalEntryID = entryID
        let unrelated = food()
        for item in [linked, snapshot, unrelated] { context.insert(item) }
        try context.save()
        let descriptor = FetchDescriptor<SavedFood>(predicate: JournalFoodImageLookup.predicate(entryID: entryID, savedFoodID: linked.id))
        let candidates = try context.fetch(descriptor)
        #expect(Set(candidates.map(\.id)) == Set([linked.id, snapshot.id]))
        #expect(JournalFoodImageLookup.food(in: candidates, entryID: entryID, savedFoodID: linked.id)?.id == snapshot.id)
        linked.generatedIconImageData = Data([4, 5, 6])
        #expect(JournalFoodImageLookup.food(in: candidates, entryID: entryID, savedFoodID: linked.id)?.id == linked.id)
        let snapshotOnly = try context.fetch(FetchDescriptor<SavedFood>(predicate: JournalFoodImageLookup.predicate(entryID: entryID, savedFoodID: nil)))
        #expect(snapshotOnly.map(\.id) == [snapshot.id])
    }
}
