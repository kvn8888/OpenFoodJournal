// OpenFoodJournal — Modular Hub Settings: gate, tokens and pure models
// AGPL-3.0 License
//
// Everything in this file is UI-free math or vocabulary so the hub's root
// summaries (macro bar, AI readiness, search) are unit-testable.

import SwiftUI
import UIKit

// MARK: - Feature gate

enum SettingsHubFeature {
    static func isEnabled(in _: OFJBuildEnvironment? = nil) -> Bool {
        true
    }
}

// MARK: - Layout tokens

/// Values taken from the approved prototype's CSS (402 pt phone frame).
enum SettingsHubMetrics {
    static let pageGutter: CGFloat = 18
    static let moduleSpacing: CGFloat = 18
    static let moduleRadius: CGFloat = 28
    static let rowMinHeight: CGFloat = 56
    static let rowHorizontalPadding: CGFloat = 18
    static let rowSpacing: CGFloat = 16
    static let rowVerticalPadding: CGFloat = 15
    static let iconSize: CGFloat = 22
    /// Separator inset when a module's rows lead with icons (18 + 22 + 16).
    static let iconSeparatorInset: CGFloat = 56
    static let headerLeading: CGFloat = 18
    static let fieldRadius: CGFloat = 14
    static let macroTrackHeight: CGFloat = 5
    static let macroSegmentGap: CGFloat = 2
    /// A segment narrower than this share of macro calories cannot hold a
    /// readable centered label, so the bar switches to an equal-width legend.
    static let macroLegendThreshold: Double = 0.20
}

// MARK: - Color tokens

/// Adaptive colors from the prototype's `:root` tokens. The canvas is a pure
/// black or light gray, with hairline-bordered modules on top.
enum SettingsHubColor {
    static let canvas = dynamic(light: 0xF2F2F4, dark: 0x000000)
    static let module = dynamic(light: 0xFFFFFF, dark: 0x151517)
    static let hairline = dynamic(light: (0x000000, 0.07), dark: (0xFFFFFF, 0.09))
    static let separator = dynamic(light: (0x000000, 0.075), dark: (0xFFFFFF, 0.075))
    static let fill = dynamic(light: (0x000000, 0.05), dark: (0xFFFFFF, 0.08))
    static let pressed = dynamic(light: (0x000000, 0.06), dark: (0xFFFFFF, 0.07))
    static let primaryText = dynamic(light: 0x111113, dark: 0xF5F5F7)
    static let secondaryText = dynamic(light: 0x6E6E73, dark: 0x9B9BA1)
    static let tertiaryText = dynamic(light: 0xA1A1A6, dark: 0x626268)
    static let inverseBackground = dynamic(light: 0x111113, dark: 0xF5F5F7)
    static let inverseForeground = dynamic(light: 0xFFFFFF, dark: 0x000000)
    static let danger = dynamic(light: 0xE0362C, dark: 0xFF5147)
    static let warning = dynamic(light: 0xC75F00, dark: 0xFF9F0A)
    static let ready = dynamic(light: 0x1F8F3F, dark: 0x32D74B)

    /// Solid vivid macro colors from the approved Daily targets bar. They are
    /// intentionally identical in Light and Dark.
    static let protein = Color(hex: 0x0A84FF)
    static let carbs = Color(hex: 0x32D74B)
    static let fat = Color(hex: 0xFFD60A)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        dynamic(light: (light, 1), dark: (dark, 1))
    }

    private static func dynamic(light: (UInt32, CGFloat), dark: (UInt32, CGFloat)) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(hex: value.0, alpha: value.1)
        })
    }
}

private extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex, alpha: 1))
    }
}

// MARK: - Icons

/// The approved mixed icon set: integrations and food-bank from Sol; about,
/// key, assistant and reset from Astra; the prototype's mappings for the rest.
/// Each is a template SVG in `Assets.xcassets/SettingsHub`.
enum SettingsHubIcon: String, CaseIterable, Sendable {
    case appearance, journal, goals, mealSchedule, scan, assistant, research
    case foodBank, usage, integrations, data, about, buildEnvironment, key
    case health, cloud, export, `import`, privacy, code, diagnostics, info
    case reset, image, settings, chevron, search, check, external, whatsNew

    var assetName: String {
        let name = rawValue.prefix(1).uppercased() + rawValue.dropFirst()
        return "SettingsIcon\(name)"
    }
}

// MARK: - Goals storage

/// `UserGoals` persists its targets with observation ignored. Hub views bind
/// the same keys and defaults through `@AppStorage` so changes re-render.
enum SettingsHubGoalKeys {
    static let calories = "goals.calories"
    static let protein = "goals.protein"
    static let carbs = "goals.carbs"
    static let fat = "goals.fat"
    static let defaultCalories: Double = 2000
    static let defaultProtein: Double = 150
    static let defaultCarbs: Double = 200
    static let defaultFat: Double = 65
}

// MARK: - Credentials

/// Every BYOK credential Settings manages, keyed by its Keychain account.
enum SettingsHubCredential: String, CaseIterable, Identifiable, Hashable, Sendable {
    case gemini, openRouter, azureOpenAI, openAI, anthropic, museSpark, openAICompatible
    case tavily, parallel, exa

    var id: String { rawValue }

    static let modelCredentials: [Self] = [.openAI, .gemini, .openRouter, .azureOpenAI, .anthropic, .museSpark, .openAICompatible]
    static let researchCredentials: [Self] = [.tavily, .parallel, .exa]

    init(scan provider: AIProvider) {
        switch provider {
        case .gemini: self = .gemini
        case .openRouter: self = .openRouter
        case .openAICompatible: self = .openAICompatible
        }
    }

    init(assistant provider: AssistantProvider) {
        switch provider {
        case .gemini: self = .gemini
        case .openRouter: self = .openRouter
        case .azureOpenAI: self = .azureOpenAI
        case .openAI: self = .openAI
        case .anthropic: self = .anthropic
        case .museSpark: self = .museSpark
        case .openAICompatible: self = .openAICompatible
        }
    }

    init?(research provider: AssistantResearchProvider) {
        switch provider {
        case .modelProvider: return nil
        case .tavily: self = .tavily
        case .parallel: self = .parallel
        case .exa: self = .exa
        }
    }

    init(iconImage provider: FoodIconImageProvider) {
        switch provider {
        case .openAI: self = .openAI
        case .gemini: self = .gemini
        case .openAICompatible: self = .openAICompatible
        }
    }

    var account: String {
        switch self {
        case .gemini: KeychainService.geminiAPIKeyAccount
        case .openRouter: KeychainService.openRouterAPIKeyAccount
        case .azureOpenAI: KeychainService.azureOpenAIAPIKeyAccount
        case .openAI: KeychainService.openAIAPIKeyAccount
        case .anthropic: KeychainService.anthropicAPIKeyAccount
        case .museSpark: KeychainService.museSparkAPIKeyAccount
        case .openAICompatible: KeychainService.openAICompatibleAPIKeyAccount
        case .tavily: KeychainService.tavilyAPIKeyAccount
        case .parallel: KeychainService.parallelAPIKeyAccount
        case .exa: KeychainService.exaAPIKeyAccount
        }
    }

    var displayName: String {
        switch self {
        case .gemini: "Gemini"
        case .openRouter: "OpenRouter"
        case .azureOpenAI: "Azure OpenAI"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .museSpark: "Muse Spark"
        case .openAICompatible: "OpenAI-Compatible"
        case .tavily: "Tavily"
        case .parallel: "Parallel"
        case .exa: "Exa"
        }
    }

    var placeholder: String {
        switch self {
        case .museSpark: "Paste your Meta Model API key"
        case .openAICompatible: "Paste your API key"
        default: "Paste your \(displayName) API key"
        }
    }

    /// Where a user creates or manages this key, carried over from the
    /// production Settings links.
    var managementURL: URL {
        let string = switch self {
        case .gemini: "https://aistudio.google.com/apikey"
        case .openRouter: "https://openrouter.ai/keys"
        case .azureOpenAI: "https://portal.azure.com"
        case .openAI: "https://platform.openai.com/api-keys"
        case .anthropic: "https://console.anthropic.com/settings/keys"
        case .museSpark, .openAICompatible: "https://dev.meta.ai"
        case .tavily: "https://app.tavily.com/home"
        case .parallel: "https://platform.parallel.ai"
        case .exa: "https://dashboard.exa.ai/api-keys"
        }
        return URL(string: string)!
    }

    var managementTitle: String {
        switch self {
        case .azureOpenAI: "Get a key in the Azure portal"
        case .openAICompatible: "Get a key for Meta models"
        default: "Get a key at \(managementURL.host() ?? managementURL.absoluteString)"
        }
    }
}

/// Keychain presence for every Settings credential. Values never leave
/// Keychain; the hub only tracks whether each one is saved.
@MainActor
@Observable
final class SettingsHubCredentialStatus {
    private(set) var saved: Set<SettingsHubCredential> = []

    func refresh() {
        saved = Set(SettingsHubCredential.allCases.filter { KeychainService.load(for: $0.account) != nil })
    }

    func isSaved(_ credential: SettingsHubCredential) -> Bool {
        saved.contains(credential)
    }

    @discardableResult
    func save(_ value: String, for credential: SettingsHubCredential) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, KeychainService.save(trimmed, for: credential.account) else { return false }
        saved.insert(credential)
        return true
    }

    func remove(_ credential: SettingsHubCredential) {
        KeychainService.delete(for: credential.account)
        saved.remove(credential)
    }
}

// MARK: - AI readiness

/// The capabilities and credentials the current provider choices depend on.
struct SettingsHubAIUsage: Equatable {
    var assistant: AssistantProvider
    var research: AssistantResearchProvider
    var iconGenerationEnabled: Bool
    var usesGeneratedImages: Bool
    var iconImageProvider: FoodIconImageProvider

    var assistantCredential: SettingsHubCredential { .init(assistant: assistant) }
    var researchCredential: SettingsHubCredential? { .init(research: research) }
    var iconCredential: SettingsHubCredential {
        usesGeneratedImages ? .init(iconImage: iconImageProvider) : assistantCredential
    }

    /// Features that use a credential, in the prototype's order.
    func features(using credential: SettingsHubCredential) -> [String] {
        var features: [String] = []
        if assistantCredential == credential { features.append("Assistant") }
        if researchCredential == credential { features.append("Research") }
        if iconGenerationEnabled && iconCredential == credential { features.append("Food icons") }
        return features
    }

    /// Distinct credentials the current choices need, in first-use order.
    var credentialsInUse: [SettingsHubCredential] {
        var result: [SettingsHubCredential] = []
        for credential in [assistantCredential, researchCredential, iconGenerationEnabled ? iconCredential : nil] {
            if let credential, !result.contains(credential) { result.append(credential) }
        }
        return result
    }
}

enum SettingsHubReadiness: Equatable {
    case ready
    case keyNeeded

    init(credential: SettingsHubCredential?, saved: Set<SettingsHubCredential>) {
        guard let credential else { self = .ready; return }
        self = saved.contains(credential) ? .ready : .keyNeeded
    }

    var title: String {
        switch self {
        case .ready: "Ready"
        case .keyNeeded: "Key needed"
        }
    }
}

// MARK: - Daily targets macro bar

/// Gram labels over a thin segmented bar whose widths are each macro's share
/// of macro-derived (Atwater) calories.
struct SettingsHubMacroBreakdown: Equatable {
    struct Macro: Equatable, Identifiable {
        enum Kind: String, CaseIterable { case protein, carbs, fat }
        var kind: Kind
        var grams: Double
        var calories: Double
        var id: Kind { kind }

        var name: String {
            switch kind {
            case .protein: "Protein"
            case .carbs: "Carbs"
            case .fat: "Fat"
            }
        }

        var color: Color {
            switch kind {
            case .protein: SettingsHubColor.protein
            case .carbs: SettingsHubColor.carbs
            case .fat: SettingsHubColor.fat
            }
        }
    }

    var macros: [Macro]

    init(protein: Double, carbs: Double, fat: Double) {
        let grams = [max(0, protein), max(0, carbs), max(0, fat)]
        macros = zip(Macro.Kind.allCases, grams).map { kind, grams in
            Macro(kind: kind, grams: grams, calories: grams * (kind == .fat ? 9 : 4))
        }
    }

    var totalCalories: Double { macros.reduce(0) { $0 + $1.calories } }

    func share(of kind: Macro.Kind) -> Double {
        let total = totalCalories
        guard total > 0, let macro = macros.first(where: { $0.kind == kind }) else { return 0 }
        return macro.calories / total
    }

    /// True when any segment is too narrow for a centered label; labels then
    /// use equal columns with color-keyed dots while the bar stays proportional.
    var usesLegend: Bool {
        totalCalories == 0 || macros.contains { share(of: $0.kind) < SettingsHubMetrics.macroLegendThreshold }
    }

    /// Column weights for the labels above the bar.
    var labelWeights: [Double] {
        usesLegend ? macros.map { _ in 1 } : macros.map(\.calories)
    }

    /// Segments drawn in the bar; zero-calorie macros are omitted.
    var segments: [Macro] { macros.filter { $0.calories > 0 } }
}

/// Lays children side by side with widths proportional to `weights`, like a
/// CSS grid with `fr` columns and a fixed gap.
struct SettingsHubWeightedRowLayout: Layout {
    var weights: [Double]
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(subviews.count - 1, 0))
        let widths = columnWidths(total: width, count: subviews.count)
        let height = zip(subviews, widths).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: proposal.height)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let widths = columnWidths(total: bounds.width, count: subviews.count)
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths) {
            subview.place(
                at: CGPoint(x: x, y: bounds.maxY),
                anchor: .bottomLeading,
                proposal: ProposedViewSize(width: width, height: bounds.height)
            )
            x += width + spacing
        }
    }

    func columnWidths(total: CGFloat, count: Int) -> [CGFloat] {
        guard count > 0 else { return [] }
        let usable = max(0, total - spacing * CGFloat(count - 1))
        let used = (0..<count).map { $0 < weights.count ? max(0, weights[$0]) : 0 }
        let sum = used.reduce(0, +)
        guard sum > 0 else { return Array(repeating: usable / CGFloat(count), count: count) }
        return used.map { usable * CGFloat($0 / sum) }
    }
}

// MARK: - Navigation

enum SettingsHubRoute: Hashable {
    case environment
    case experiments
    case appearance
    case journalBackground
    case goalsMeals
    case micronutrientGoals
    case ai
    case assistant
    case research
    case keys
    case key(SettingsHubCredential)
    case usage
    case foodBank
    case shelf
    case foodIcons
    case connections
    case appleHealth
    case turso
    case data
    case safety
    case disclaimers
    case about
    case assistantInstructions
    case savedPrompts
}

// MARK: - Search

struct SettingsHubSearchEntry: Identifiable, Equatable {
    var icon: SettingsHubIcon
    var title: String
    var crumb: String
    var route: SettingsHubRoute
    var keywords: String

    var id: String { "\(title)|\(crumb)" }
}

/// About 20 indexed settings, matched when every typed word appears in the
/// title, breadcrumb, or keywords (case-insensitive).
enum SettingsHubSearchIndex {
    static func entries(in environment: OFJBuildEnvironment = .current, collection: FoodCollectionName = .savedFoods, isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad) -> [SettingsHubSearchEntry] {
        var entries: [SettingsHubSearchEntry] = [
            .init(icon: .appearance, title: "Accent color", crumb: "Appearance", route: .appearance, keywords: "color theme blue orange green purple tint"),
            .init(icon: .journal, title: "Journal background gradient", crumb: "Appearance", route: .journalBackground, keywords: "color colour gradient glow background tint calorie state below near met over strength intensity theme ring weight loss"),
            .init(icon: .image, title: "Tap to resize food artwork", crumb: "Appearance", route: .appearance, keywords: "log food image icon expand compact"),
            .init(icon: .foodBank, title: "Use Pantry instead of Saved Foods", crumb: "Appearance", route: .appearance, keywords: "rename collection naming pantry saved foods food bank"),
            .init(icon: .image, title: "Show food images", crumb: "Appearance", route: .appearance, keywords: "journal photos pictures thumbnails"),
            .init(icon: .goals, title: "Daily goals", crumb: "Goals & meals", route: .goalsMeals, keywords: "calories protein carbs fat macro targets kcal"),
            .init(icon: .goals, title: "Micronutrient goals", crumb: "Goals & meals", route: .micronutrientGoals, keywords: "daily value personal target " + KnownMicronutrients.all.map(\.name).joined(separator: " ")),
            .init(icon: .mealSchedule, title: "Meal schedule", crumb: "Goals & meals", route: .goalsMeals, keywords: "breakfast lunch dinner time snack windows"),
            .init(icon: .assistant, title: "Assistant model", crumb: "AI & models", route: .assistant, keywords: "scanning quick analyze scan camera photos nutrition label gemini openrouter chat azure openai anthropic muse spark fast smart context deployment"),
            .init(icon: .research, title: "Web research", crumb: "AI & models", route: .research, keywords: "tavily parallel exa search sources citations"),
            .init(icon: .key, title: "API keys", crumb: "AI & models", route: .keys, keywords: "keychain secret token credential gemini openrouter anthropic openai azure"),
            .init(icon: .usage, title: "Usage & cost", crumb: "AI & models", route: .usage, keywords: "tokens requests billing reset spend estimate"),
            .init(icon: .foodBank, title: collection.title, crumb: "Settings", route: .foodBank, keywords: "food bank reusable foods saved foods pantry"),
            .init(icon: .foodBank, title: "Shelf recommendations", crumb: collection.title, route: .shelf, keywords: "good fits suggestions sodium caps intent saved foods pantry"),
            .init(icon: .image, title: "Food icons", crumb: collection.title, route: .foodIcons, keywords: "emoji generate images missing storage saved foods pantry"),
            .init(icon: .health, title: "Apple Health", crumb: "Health & connections", route: .appleHealth, keywords: "healthkit sync repair write"),
            .init(icon: .cloud, title: "Turso mirror", crumb: "Health & connections", route: .turso, keywords: "database libsql sync migrations mirror"),
            .init(icon: .cloud, title: "iCloud sync", crumb: "Data & backup", route: .data, keywords: "icloud cloudkit sync account status transfer available"),
            .init(icon: .export, title: "Export & backup", crumb: "Data & backup", route: .data, keywords: "csv spreadsheet json import restore"),
            .init(icon: .diagnostics, title: "AI diagnostics", crumb: "Data & backup", route: .data, keywords: "logs clear export debug"),
            .init(icon: .privacy, title: "Privacy & safety", crumb: "Settings", route: .safety, keywords: "medical disclaimer data handling keychain"),
            .init(icon: .info, title: "Sources & disclaimers", crumb: "Privacy & safety", route: .disclaimers, keywords: "fda usda atwater daily value references"),
            .init(icon: .about, title: "About & onboarding", crumb: "About", route: .about, keywords: "version source code bug github license agpl"),
        ]
        #if !PREVIEW || OFF_LABEL_UPLOAD
        entries.append(.init(icon: .integrations, title: "Open Food Facts", crumb: "Health & connections", route: .connections, keywords: "contribute upload barcode off"))
        #endif
        if environment != .release {
            if isPad {
                entries.append(.init(icon: .journal, title: "iPad Journal design", crumb: "Experiments", route: .experiments, keywords: "experiment experimental focus table by meal by size side cards layout macro"))
            }
            entries.append(.init(icon: .journal, title: "Calendar style", crumb: "Experiments", route: .experiments, keywords: "experiment experimental journal week strip pills classic design"))
            entries.append(.init(icon: .buildEnvironment, title: "Build environment", crumb: "Settings", route: .environment, keywords: "bundle icloud preview debug uat container"))
        }
        if AssistantSavedPromptsFeature.isEnabled(in: environment) {
            entries.append(.init(icon: .code, title: "Assistant instructions", crumb: "Assistant", route: .assistantInstructions, keywords: "system prompt custom default persona rules restore"))
            entries.append(.init(icon: .journal, title: "Saved prompts", crumb: "Assistant", route: .savedPrompts, keywords: "prompt shortcut reorder rename icon starter suggestions"))
        }
        #if PREVIEW
        if environment == .preview {
            entries.append(.init(icon: .journal, title: "Add sample journal", crumb: "Build environment", route: .environment, keywords: "seed demo mock data history"))
        }
        #endif
        return entries
    }

    static func results(for query: String, in environment: OFJBuildEnvironment = .current, collection: FoodCollectionName = .savedFoods, isPad: Bool = UIDevice.current.userInterfaceIdiom == .pad) -> [SettingsHubSearchEntry] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return [] }
        return entries(in: environment, collection: collection, isPad: isPad).filter { entry in
            let haystack = "\(entry.title) \(entry.crumb) \(entry.keywords)".lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }
}

// MARK: - Formatting

enum SettingsHubFormat {
    /// Two decimals for normal totals; small totals keep production precision
    /// so a real spend never reads as $0.00.
    static func cost(_ value: Double) -> String {
        guard value > 0 else { return "$0.00" }
        if value < 0.0001 { return "<$0.0001" }
        if value < 0.01 { return String(format: "$%.4f", locale: Locale(identifier: "en_US_POSIX"), value) }
        return String(format: "$%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func compact(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }
}
