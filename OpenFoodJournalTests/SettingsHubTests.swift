// OpenFoodJournal — Modular Hub Settings tests
// AGPL-3.0 License

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct SettingsHubTests {
    @Test("Modular Hub is available in all builds")
    func featureGate() {
        #expect(SettingsHubFeature.isEnabled(in: .debug))
        #expect(SettingsHubFeature.isEnabled(in: .preview))
        #expect(SettingsHubFeature.isEnabled(in: .release))
    }

    // MARK: Daily targets bar

    @Test("macro widths follow each macro's share of Atwater calories")
    func macroShares() {
        // 150 g protein, 220 g carbs, 70 g fat → 600 / 880 / 630 kcal.
        let breakdown = SettingsHubMacroBreakdown(protein: 150, carbs: 220, fat: 70)
        #expect(breakdown.totalCalories == 2110)
        #expect(abs(breakdown.share(of: .protein) - 600.0 / 2110) < 0.0001)
        #expect(abs(breakdown.share(of: .carbs) - 880.0 / 2110) < 0.0001)
        #expect(abs(breakdown.share(of: .fat) - 630.0 / 2110) < 0.0001)
        #expect(!breakdown.usesLegend)
        #expect(breakdown.labelWeights == [600, 880, 630])
        #expect(breakdown.segments.map(\.kind) == [.protein, .carbs, .fat])
    }

    @Test("a narrow segment switches labels to an equal-width legend but keeps the bar proportional")
    func macroLegend() {
        // Fat at 10 g → 90 kcal of 1,290 (7%), too narrow for a centered label.
        let breakdown = SettingsHubMacroBreakdown(protein: 150, carbs: 150, fat: 10)
        #expect(breakdown.usesLegend)
        #expect(breakdown.labelWeights == [1, 1, 1])
        #expect(breakdown.segments.map(\.calories) == [600, 600, 90])
    }

    @Test("zero macros omit their segment and empty goals use the legend")
    func macroZero() {
        let noFat = SettingsHubMacroBreakdown(protein: 100, carbs: 100, fat: 0)
        #expect(noFat.segments.map(\.kind) == [.protein, .carbs])
        #expect(noFat.usesLegend)
        let empty = SettingsHubMacroBreakdown(protein: 0, carbs: 0, fat: 0)
        #expect(empty.segments.isEmpty)
        #expect(empty.usesLegend)
        #expect(empty.share(of: .protein) == 0)
        #expect(SettingsHubMacroBreakdown(protein: -5, carbs: 10, fat: 0).macros[0].grams == 0)
    }

    @Test("approved vivid macro colors are used in both appearances")
    func macroColors() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            #expect(hex(SettingsHubColor.protein, traits) == 0x0A84FF)
            #expect(hex(SettingsHubColor.carbs, traits) == 0x32D74B)
            #expect(hex(SettingsHubColor.fat, traits) == 0xFFD60A)
        }
    }

    @Test("weighted layout splits width by weight after fixed gaps")
    func weightedLayout() {
        let layout = SettingsHubWeightedRowLayout(weights: [600, 880, 630], spacing: 2)
        let widths = layout.columnWidths(total: 326, count: 3)
        #expect(abs(widths.reduce(0, +) - 322) < 0.001)
        #expect(abs(widths[1] - 322 * 880 / 2110) < 0.001)
        let fallback = SettingsHubWeightedRowLayout(weights: [0, 0], spacing: 2).columnWidths(total: 102, count: 2)
        #expect(fallback == [50, 50])
    }

    // MARK: AI readiness

    @Test("readiness is Ready without a needed key, or when the key is saved")
    func readiness() {
        #expect(SettingsHubReadiness(credential: nil, saved: []) == .ready)
        #expect(SettingsHubReadiness(credential: .gemini, saved: [.gemini]) == .ready)
        #expect(SettingsHubReadiness(credential: .tavily, saved: [.gemini]) == .keyNeeded)
        #expect(SettingsHubReadiness.keyNeeded.title == "Key needed")
    }

    @Test("credential usage follows provider choices, including food icons")
    func credentialUsage() {
        var usage = SettingsHubAIUsage(
            assistant: .gemini,
            research: .modelProvider,
            iconGenerationEnabled: false,
            usesGeneratedImages: false,
            iconImageProvider: .gemini
        )
        #expect(usage.features(using: .gemini) == ["Assistant"])
        #expect(usage.credentialsInUse == [.gemini])

        usage.assistant = .azureOpenAI
        usage.research = .exa
        usage.iconGenerationEnabled = true
        usage.usesGeneratedImages = true
        usage.iconImageProvider = .openAICompatible
        #expect(usage.features(using: .gemini).isEmpty)
        #expect(usage.features(using: .exa) == ["Research"])
        #expect(usage.features(using: .openAICompatible) == ["Food icons"])
        #expect(usage.credentialsInUse == [.azureOpenAI, .exa, .openAICompatible])

        usage.usesGeneratedImages = false
        #expect(usage.iconCredential == .azureOpenAI)
    }

    @Test("every provider maps to the Keychain account production Settings uses")
    func credentialAccounts() {
        for provider in AIProvider.allCases {
            #expect(SettingsHubCredential(scan: provider).account == provider.keychainAccount)
        }
        for provider in AssistantProvider.allCases {
            #expect(SettingsHubCredential(assistant: provider).account == provider.keychainAccount)
        }
        #expect(SettingsHubCredential(research: .modelProvider) == nil)
        #expect(SettingsHubCredential(research: .tavily)?.account == KeychainService.tavilyAPIKeyAccount)
        #expect(Set(SettingsHubCredential.allCases.map(\.account)).count == 10)
        #expect(SettingsHubCredential.modelCredentials.count + SettingsHubCredential.researchCredentials.count == 10)
    }

    // MARK: Search

    @Test("search matches every term across title, breadcrumb, and keywords")
    func search() {
        #expect(SettingsHubSearchIndex.results(for: "show food images", in: .preview).map(\.route) == [.appearance])
        #expect(SettingsHubSearchIndex.results(for: "TAVILY", in: .preview).map(\.title) == ["Web research"])
        #expect(SettingsHubSearchIndex.results(for: "  ", in: .preview).isEmpty)
        #expect(SettingsHubSearchIndex.results(for: "breakfast", in: .preview).map(\.title) == ["Meal schedule"])
        #expect(SettingsHubSearchIndex.results(for: "sodium", in: .preview).map(\.route).contains(.micronutrientGoals))
        #expect(SettingsHubSearchIndex.results(for: "zzz", in: .preview).isEmpty)
    }

    @Test("Build environment is searchable only outside Release")
    func searchEnvironment() {
        #expect(SettingsHubSearchIndex.results(for: "bundle", in: .preview).map(\.route) == [.environment])
        #expect(SettingsHubSearchIndex.results(for: "bundle", in: .release).isEmpty)
        #expect(SettingsHubSearchIndex.results(for: "calendar pills", in: .preview).map(\.route) == [.experiments])
        #expect(SettingsHubSearchIndex.results(for: "calendar pills", in: .release).isEmpty)
        #expect(JournalCalendarStyle.resolved(stored: nil, in: .preview) == .classic)
        #expect(JournalCalendarStyle.resolved(stored: "pills", in: .preview) == .pills)
        #expect(JournalCalendarStyle.resolved(stored: "pills", in: .release) == .classic)
        #expect(SettingsHubSearchIndex.results(for: "bundle", in: .debug).map(\.route) == [.environment])
        #expect(SettingsHubSearchIndex.results(for: "ipad journal table", in: .preview, isPad: true).map(\.route) == [.experiments])
        #expect(SettingsHubSearchIndex.results(for: "ipad journal table", in: .preview, isPad: false).isEmpty)
        #expect(SettingsHubSearchIndex.results(for: "ipad journal table", in: .release, isPad: true).isEmpty)
    }

    // MARK: Formatting and assets

    @Test("cost uses two decimals without hiding small real spend")
    func costFormat() {
        #expect(SettingsHubFormat.cost(0) == "$0.00")
        #expect(SettingsHubFormat.cost(3.4219) == "$3.42")
        #expect(SettingsHubFormat.cost(0.0042) == "$0.0042")
        #expect(SettingsHubFormat.cost(0.00001) == "<$0.0001")
    }

    @Test("goal keys and defaults match UserGoals")
    func goalKeys() {
        // UserGoals stores to the standard domain; compare its declared
        // defaults by reading through a fresh instance with nothing stored.
        let defaults = UserDefaults.standard
        let keys = [SettingsHubGoalKeys.calories, SettingsHubGoalKeys.protein, SettingsHubGoalKeys.carbs, SettingsHubGoalKeys.fat]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }
        let goals = UserGoals()
        #expect(goals.dailyCalories == SettingsHubGoalKeys.defaultCalories)
        #expect(goals.dailyProtein == SettingsHubGoalKeys.defaultProtein)
        #expect(goals.dailyCarbs == SettingsHubGoalKeys.defaultCarbs)
        #expect(goals.dailyFat == SettingsHubGoalKeys.defaultFat)
        goals.dailyFat = 71
        #expect(defaults.double(forKey: SettingsHubGoalKeys.fat) == 71)
    }

    @Test("every hub icon has a template asset")
    func iconAssets() {
        for icon in SettingsHubIcon.allCases {
            #expect(UIImage(named: icon.assetName) != nil, "Missing asset \(icon.assetName)")
        }
    }

    private func hex(_ color: Color, _ traits: UITraitCollection) -> UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (UInt32((red * 255).rounded()) << 16) | (UInt32((green * 255).rounded()) << 8) | UInt32((blue * 255).rounded())
    }
}
