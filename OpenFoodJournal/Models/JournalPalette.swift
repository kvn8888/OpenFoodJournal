import SwiftUI

/// Local appearance overrides. An absent color keeps its adaptive system default.
struct JournalPalette: Codable, Equatable {
    typealias State = OFJColor.JournalCalorieState
    static let storageKey = "appearance.journalPalette.v1"

    struct Colors: Codable, Equatable {
        var inner: UInt32?
        var outer: UInt32?
        var ring: UInt32?
    }

    enum Part: CaseIterable {
        case inner, outer, ring

        var label: String {
            switch self {
            case .inner: "Inner color"
            case .outer: "Outer color"
            case .ring: "Calendar ring"
            }
        }

        var keyPath: WritableKeyPath<Colors, UInt32?> {
            switch self {
            case .inner: \.inner
            case .outer: \.outer
            case .ring: \.ring
            }
        }
    }

    private var colors: [String: Colors] = [:]
    var strength = 100
    private(set) var linkNear = true

    static func read(_ data: Data) -> Self {
        guard var palette = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        palette.strength = min(200, max(0, palette.strength))
        return palette
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    private func source(_ state: State, _ part: Part) -> String {
        (state == .approachingGoal && linkNear && part != .ring ? State.belowGoal : state).rawValue
    }

    func value(_ part: Part, for state: State) -> UInt32? {
        colors[source(state, part)]?[keyPath: part.keyPath]
    }

    mutating func set(_ part: Part, for state: State, to value: UInt32?) {
        let key = source(state, part)
        var overrides = colors[key] ?? Colors()
        overrides[keyPath: part.keyPath] = value
        colors[key] = overrides == Colors() ? nil : overrides
    }

    mutating func setLinkNear(_ linked: Bool) {
        guard linked != linkNear else { return }
        let below = colors[State.belowGoal.rawValue] ?? Colors()
        linkNear = false
        set(.inner, for: .approachingGoal, to: linked ? nil : below.inner)
        set(.outer, for: .approachingGoal, to: linked ? nil : below.outer)
        linkNear = linked
    }

    static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    func color(_ part: Part, for state: State) -> Color {
        if let rgb = value(part, for: state) { return Self.color(rgb) }
        switch part {
        case .ring: return state.ringColor
        case .inner: return state.gradientStops.inner
        case .outer: return state.gradientStops.outer
        }
    }
}

extension EnvironmentValues {
    @Entry var journalPalette = JournalPalette()
}

/// Simple appearance choices reuse the existing Codable palette, rather than
/// adding a second preference that could disagree with the advanced editor or
/// older backups. The new colored choices are uniform across progress states:
/// their hues (and rendered opacity) carry no message about intake.
enum JournalGradientPreset: String, CaseIterable, Identifiable {
    case appDefault
    case mint
    case ocean
    case lavender
    case off

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appDefault: "Default"
        case .mint: "Mint"
        case .ocean: "Ocean"
        case .lavender: "Lavender"
        case .off: "Off"
        }
    }

    var subtitle: String {
        switch self {
        case .appDefault: "Original appearance"
        case .mint: "Soft mint and teal tones"
        case .ocean: "Blue and indigo tones"
        case .lavender: "Lavender and violet tones"
        case .off: "No background glow"
        }
    }

    private var colors: (inner: UInt32?, outer: UInt32?) {
        switch self {
        case .appDefault, .off: (nil, nil)
        case .mint: (0x74D3BE, 0x349D91)
        case .ocean: (0x80C5F6, 0x5376CB)
        case .lavender: (0xBAA8F3, 0x9278C8)
        }
    }

    /// Recognize the underlying colors even while the glow is off. Calendar
    /// ring preferences and glow strength do not change the selected hue.
    static func colorPreset(for palette: JournalPalette) -> Self? {
        allCases.first { preset in
            guard preset != .off else { return false }
            return JournalPalette.State.allCases.allSatisfy { state in
                palette.value(.inner, for: state) == preset.colors.inner
                    && palette.value(.outer, for: state) == preset.colors.outer
            }
        }
    }

    static func selected(in palette: JournalPalette) -> Self? {
        palette.strength == 0 ? .off : colorPreset(for: palette)
    }

    static func displayName(for palette: JournalPalette) -> String {
        selected(in: palette)?.title ?? "Custom"
    }

    static func usesUniformGlow(_ palette: JournalPalette) -> Bool {
        guard let preset = colorPreset(for: palette) else { return false }
        return preset != .appDefault
    }

    func replacesCustomGradient(in palette: JournalPalette) -> Bool {
        self != .off && Self.colorPreset(for: palette) == nil
    }

    /// Off hides the glow without discarding advanced colors. Applying a hue
    /// changes gradient colors only; preserve all ring overrides, linkage
    /// preference, and nonzero strength. Explicitly enabling glow uses 100%
    /// if it was off.
    func applying(to palette: JournalPalette) -> JournalPalette {
        var next = palette
        if self == .off {
            next.strength = 0
            return next
        }
        for state in JournalPalette.State.allCases {
            next.set(.inner, for: state, to: colors.inner)
            next.set(.outer, for: state, to: colors.outer)
        }
        if next.strength == 0 { next.strength = 100 }
        return next
    }
}
