// OpenFoodJournal — executable UI foundations
// AGPL-3.0 License

import SwiftUI
import UIKit

/// User-selectable app accents. The persisted value is intentionally small and
/// provider-independent so it can travel in backups without coupling UI state
/// to SwiftData or CloudKit model migrations.
enum OFJAccentTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case systemBlue
    case harvestOrange
    case leafGreen
    case berryPurple

    static let storageKey = "appearance.accentTheme"
    static let defaultTheme = OFJAccentTheme.systemBlue

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .systemBlue: "Blue"
        case .harvestOrange: "Harvest Orange"
        case .leafGreen: "Leaf Green"
        case .berryPurple: "Berry Purple"
        }
    }

    var accentColor: Color {
        switch self {
        case .systemBlue: .blue
        case .harvestOrange: OFJColor.harvestOrangeAccentRGB.color
        case .leafGreen: .green
        case .berryPurple: .purple
        }
    }

    static func resolved(from rawValue: String) -> OFJAccentTheme {
        OFJAccentTheme(rawValue: rawValue) ?? defaultTheme
    }
}

extension EnvironmentValues {
    @Entry var ofjAccentTheme: OFJAccentTheme = OFJAccentTheme.defaultTheme
}

/// Canonical color roles for app chrome and nutrition data.
///
/// These values intentionally match the existing UI. Centralizing them is an
/// architectural guardrail, not authorization to recolor current screens.
enum OFJColor {
    struct SRGB8: Equatable, Sendable {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        var color: Color {
            Color(
                red: Double(red) / 255,
                green: Double(green) / 255,
                blue: Double(blue) / 255
            )
        }
    }

    static let calories = Color.orange
    static let protein = Color.blue
    static let carbohydrates = Color.green
    static let fat = Color.yellow
    // Approved neutral-pill palette; the RGB experiment stays in the playground.
    static let journalProtein = Color(red: 0.54, green: 0.58, blue: 1)
    static let journalCarbohydrates = Color(red: 0.26, green: 0.80, blue: 0.10)
    static let journalFat = Color(red: 1, green: 0.75, blue: 0)

    static let scanAction = Color.blue
    static let manualAction = Color.green
    static let containerAction = Color.orange
    static let foodBankAction = Color.purple
    static let assistantActivity = Color.blue
    static let labelConfidence = Color.teal
    static let estimateConfidence = Color.orange
    static let navigationAction = Color.blue

    /// Journal-only calorie state for the approved calendar treatment.
    /// Other progress visuals retain the existing six-band palette.
    enum JournalCalorieState: String, CaseIterable, Hashable {
        case belowGoal
        case approachingGoal
        case goalMet
        case overGoal

        var ringColor: Color {
            switch self {
            case .belowGoal:
                // Black in light mode and white in dark mode for legibility.
                Color.primary
            case .approachingGoal:
                Color.green.opacity(0.5)
            case .goalMet:
                Color.green
            case .overGoal:
                OFJColor.calendarOverGoalRGB.color
            }
        }

        var gradientStops: (inner: Color, outer: Color) {
            switch self {
            case .belowGoal, .approachingGoal: (.yellow, .orange)
            case .goalMet: (.green, .green)
            case .overGoal: (.orange, OFJColor.calendarOverGoalRGB.color)
            }
        }

        func backgroundGradientColors(for scheme: ColorScheme, palette: JournalPalette = JournalPalette()) -> [Color] {
            let dark = scheme == .dark
            let opacity: (Double, Double)
            if JournalGradientPreset.usesUniformGlow(palette) {
                // New aesthetic presets do not vary by how much was logged.
                opacity = dark ? (0.20, 0.14) : (0.14, 0.08)
            } else {
                opacity = switch self {
                case .belowGoal, .approachingGoal: dark ? (0.20, 0.20) : (0.13, 0.08)
                case .goalMet: dark ? (0.20, 0.10) : (0.14, 0.05)
                case .overGoal: dark ? (0.20, 0.15) : (0.15, 0.10)
                }
            }
            let strength = Double(palette.strength) / 100
            return [
                palette.color(.inner, for: self).opacity(opacity.0 * strength),
                palette.color(.outer, for: self).opacity(opacity.1 * strength),
                Color.clear
            ]
        }
    }

    static let calendarOverGoalRGB = SRGB8(red: 0xD8, green: 0x66, blue: 0x69)
    static let harvestOrangeAccentRGB = SRGB8(red: 0xE9, green: 0x79, blue: 0x2B)
    static let harvestLightCanvasRGB = SRGB8(red: 0xF6, green: 0xF5, blue: 0xF3)
    static let harvestLightCardRGB = SRGB8(red: 0xFF, green: 0xFF, blue: 0xFF)
    static let harvestDarkCanvasRGB = SRGB8(red: 0x20, green: 0x20, blue: 0x1F)
    static let harvestDarkCardRGB = SRGB8(red: 0x2A, green: 0x2A, blue: 0x28)

    /// Harvest Orange carries its warm tonal surfaces into Log Food. Other
    /// accents keep the platform grouped surfaces while still tinting controls.
    static func logFoodCanvas(
        for theme: OFJAccentTheme,
        colorScheme: ColorScheme
    ) -> Color {
        guard theme == .harvestOrange else {
            return Color(uiColor: .systemGroupedBackground)
        }
        return colorScheme == .dark
            ? harvestDarkCanvasRGB.color
            : harvestLightCanvasRGB.color
    }

    static func logFoodCard(
        for theme: OFJAccentTheme,
        colorScheme: ColorScheme
    ) -> Color {
        guard theme == .harvestOrange else {
            return Color(uiColor: .secondarySystemGroupedBackground)
        }
        return colorScheme == .dark
            ? harvestDarkCardRGB.color
            : harvestLightCardRGB.color
    }

    static func journalCalorieState(for ratio: Double) -> JournalCalorieState {
        switch ratio {
        case ..<0.80: .belowGoal
        case 0.80..<0.95: .approachingGoal
        case 0.95..<1.05: .goalMet
        default: .overGoal
        }
    }

    enum ProgressBand: CaseIterable {
        case under
        case nearing
        case approaching
        case met
        case slightlyOver
        case farOver

        var color: Color {
            switch self {
            case .under: .red
            case .nearing: .yellow
            case .approaching: Color.green.opacity(0.6)
            case .met: .green
            case .slightlyOver: .orange
            case .farOver: .purple
            }
        }
    }

    static func progressBand(for ratio: Double) -> ProgressBand {
        switch ratio {
        case ..<0.50: .under
        case 0.50..<0.80: .nearing
        case 0.80..<0.95: .approaching
        case 0.95..<1.05: .met
        case 1.05..<1.20: .slightlyOver
        default: .farOver
        }
    }

    static func progress(for ratio: Double) -> Color {
        progressBand(for: ratio).color
    }
}

/// Shared spacing scale. Existing call sites migrate to these values
/// incrementally so architecture work does not become an accidental redesign.
enum OFJSpace {
    static let s1: CGFloat = 1
    static let s2: CGFloat = 2
    static let s3: CGFloat = 3
    static let s4: CGFloat = 4
    static let s5: CGFloat = 5
    static let s6: CGFloat = 6
    static let s8: CGFloat = 8
    static let s9: CGFloat = 9
    static let s12: CGFloat = 12
    static let s14: CGFloat = 14
    static let s16: CGFloat = 16
    static let s20: CGFloat = 20
    static let s24: CGFloat = 24
    static let s40: CGFloat = 40
}

/// Shape hierarchy for the current Liquid Glass design language.
enum OFJRadius {
    static let card: CGFloat = 20
    static let compactCard: CGFloat = 16
    static let control: CGFloat = 12
    static let badge: CGFloat = 8
}

/// The visible surface for ordinary app-owned inputs. Compound controls apply
/// it around their existing content so the editing area keeps one outline.
private struct OFJEditableFieldSurface: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    let cornerRadius: CGFloat

    private var outline: Color {
        if contrast == .increased { return Color(uiColor: .label).opacity(0.7) }
        if colorScheme == .dark { return Color(uiColor: .separator).opacity(0.55) }
        return Color(uiColor: .label).opacity(0.15)
    }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: shape)
            .overlay {
                shape.strokeBorder(outline, lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    /// For fields inside forms and cards that already provide their own insets.
    func ofjFieldSurface(cornerRadius: CGFloat = OFJRadius.badge) -> some View {
        modifier(OFJEditableFieldSurface(cornerRadius: cornerRadius))
    }

    /// A standalone editable field with standard content insets.
    func ofjEditableField() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, OFJSpace.s8)
            .padding(.vertical, OFJSpace.s4)
            .ofjFieldSurface()
    }
}

/// Semantic typography roles. System text styles remain the default so Dynamic
/// Type continues to work; bespoke nutrition displays retain their current size.
enum OFJType {
    static let nutritionDisplay = Font.system(size: 32, weight: .bold, design: .rounded)
    static let rowTitle = Font.body.weight(.medium)
    static let rowSubtitle = Font.caption
    static let formLabel = Font.subheadline
    static let calendarWeekday = Font.caption.weight(.semibold)
    static let calendarDay = Font.title3
    static let cameraMode = Font.caption.weight(.semibold)
    static let cameraZoom = Font.caption2.weight(.bold)
    static let macroChip = Font.system(size: 10, weight: .semibold, design: .rounded)
    static let confidenceIcon = Font.system(size: 9)
    static let confidenceText = Font.system(size: 9, weight: .medium)
}

/// Named timings prevent interaction feel from drifting between components.
enum OFJMotion {
    static let quickDuration: TimeInterval = 0.2
    static let standardDuration: TimeInterval = 0.3
    static let menuDuration: TimeInterval = 0.4
    static let menuBounce: Double = 0.3

    /// Independent motion tokens for the Assistant message composer's
    /// continuous geometry, anchored panels, content crossfades, and bounded
    /// progressive softness. Tuned to OpenFoodJournal's restrained spring feel.
    static let composerSurfaceDuration: TimeInterval = 0.34
    static let composerSurfaceBounce: Double = 0.14
    static let anchoredPanelDuration: TimeInterval = 0.24
    static let anchoredPanelBounce: Double = 0.12
    static let contentCrossfadeDuration: TimeInterval = 0.16
    static let softnessDuration: TimeInterval = 0.22

    static let quickSpring = Animation.spring(duration: quickDuration)
    static let standardSpring = Animation.spring(duration: standardDuration)
    static let menuSpring = Animation.spring(duration: menuDuration, bounce: menuBounce)
    static let standardFade = Animation.easeInOut(duration: standardDuration)

    static let composerSurfaceSpring = Animation.spring(
        duration: composerSurfaceDuration,
        bounce: composerSurfaceBounce
    )
    static let anchoredPanelSpring = Animation.spring(
        duration: anchoredPanelDuration,
        bounce: anchoredPanelBounce
    )
    static let contentCrossfade = Animation.easeOut(duration: contentCrossfadeDuration)
    static let softnessTransition = Animation.easeInOut(duration: softnessDuration)

    static func resolved(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    static func resolvedOpacity(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.12) : contentCrossfade
    }
}

/// Pure spatial falloff math for bounded progressive softness behind anchored
/// overlays: strongest at the overlay boundary (`normalizedDistance == 0`) and
/// tapering smoothly to completely sharp (`normalizedDistance == 1`).
enum OFJProgressiveSoftnessCurve {
    static func smoothstep(_ t: Double) -> Double {
        let clamped = min(max(t, 0), 1)
        return clamped * clamped * (3 - 2 * clamped)
    }

    /// Monotonic spatial + temporal effect weight in `[0, 1]`.
    static func weight(normalizedDistance distance: Double, progress: Double) -> Double {
        let clampedProgress = min(max(progress, 0), 1)
        let clampedDistance = min(max(distance, 0), 1)
        return clampedProgress * smoothstep(1 - clampedDistance)
    }

    /// Multi-stop feathered gradient ordered from top (farther from overlay,
    /// sharp) to bottom (at overlay edge, softest) to avoid visible banding.
    static func maskStops(
        progress: Double,
        color: Color = .black,
        maxOpacity: Double = 1.0,
        sampleCount: Int = 7
    ) -> [Gradient.Stop] {
        let steps = max(2, sampleCount)
        let clampedMax = min(max(maxOpacity, 0), 1)
        return (0..<steps).map { index in
            let location = Double(index) / Double(steps - 1)
            let distanceFromOverlayEdge = 1.0 - location
            let alpha = weight(normalizedDistance: distanceFromOverlayEdge, progress: progress) * clampedMax
            return Gradient.Stop(color: color.opacity(alpha), location: location)
        }
    }
}

/// Applies the app-wide transition for numeric readouts whose value changes in
/// place. Passing the underlying number (instead of only the rendered string)
/// lets SwiftUI choose the correct counting direction. Reduce Motion keeps the
/// value update immediate without the rolling glyph animation.
private struct OFJNumericTextTransitionModifier<Trigger: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let value: Double
    let trigger: Trigger

    func body(content: Content) -> some View {
        content
            .contentTransition(
                reduceMotion ? .identity : .numericText(value: value)
            )
            .animation(
                reduceMotion ? nil : OFJMotion.standardFade,
                value: trigger
            )
    }
}

extension View {
    func ofjNumericTextTransition<Value: BinaryInteger>(
        value: Value
    ) -> some View {
        modifier(OFJNumericTextTransitionModifier(value: Double(value), trigger: value))
    }

    func ofjNumericTextTransition<Value: BinaryFloatingPoint>(
        value: Value
    ) -> some View {
        modifier(OFJNumericTextTransitionModifier(value: Double(value), trigger: value))
    }

    /// Composite captions/dates can change even when their primary number does
    /// not. Animate only this text when its full content changes, using the
    /// numeric value to retain the correct counting direction.
    func ofjNumericTextTransition<Value: BinaryFloatingPoint, Trigger: Equatable>(
        value: Value, trigger: Trigger
    ) -> some View {
        modifier(OFJNumericTextTransitionModifier(value: Double(value), trigger: trigger))
    }
}

// MARK: - Scroll edges

enum OFJScrollEdges {
    static func usesSoftEdges(in _: OFJBuildEnvironment? = nil) -> Bool {
        true
    }
}

extension View {
    /// Root scroll edge style. Applied once at the tab root; it flows to
    /// every scroll view, list, form and presented sheet below it.
    func ofjScrollEdges() -> some View {
        scrollEdgeEffectStyle(OFJScrollEdges.usesSoftEdges() ? .soft : nil, for: .all)
    }

    /// Pinned bottom actions. A safe-area bar lets the scroll edge effect
    /// soften content passing beneath it; Release keeps its opaque inset.
    @ViewBuilder
    func ofjBottomBar<Bar: View>(legacyBackground: Color, @ViewBuilder bar: () -> Bar) -> some View {
        if OFJScrollEdges.usesSoftEdges() {
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0) { bar().background(legacyBackground) }
        }
    }
}

/// Shared geometry for list-backed screens and tappable controls.
enum OFJLayout {
    static let primaryPillHeight: CGFloat = 54
    // Three 40pt circles overlapped by 5pt, now expressed as a smooth pill.
    static let journalMacroDiameter: CGFloat = 40
    static let journalMacroOverlap: CGFloat = 5
    static let journalMacroPillWidth: CGFloat = 110
    static let journalRowVerticalPadding: CGFloat = 12
    static let journalGradientLocations: [CGFloat] = [0, 0.25, 1]
    static let journalGradientEndRadius: CGFloat = 800
    static let journalNutrientRingStroke: CGFloat = 4.3
    static let minimumHitTarget: CGFloat = 44
    /// One outer resting height for the Assistant's add, prompt, and send/stop
    /// surfaces. Raw glass draws inside this geometry; glass button styles are
    /// intentionally avoided because their private control insets make a
    /// 48-point label render as a taller button.
    static let assistantComposerRestingHeight: CGFloat = 48
    static let listHorizontalInset = OFJSpace.s16
    static let listVerticalInset = OFJSpace.s8
    static let calendarDayControlHeight: CGFloat = 72
    static let calendarDayRingSize: CGFloat = 40
    // Pill calendar (Settings → Experiments).
    static let calendarDayPillHeight: CGFloat = 76
    /// Widest a day pill grows, so it stays upright in wide iPad columns.
    static let calendarDayPillWidth: CGFloat = 52
    /// Even gap between the ring and the pill's rounded end.
    static let calendarDayRingInset: CGFloat = 4
    static let calendarDayPillRingSize: CGFloat = 42
    static let calendarRingLineWidth: CGFloat = 3
    /// Shared inset for the scan close/retry row. Top and leading stay equal
    /// so the X is as far from the top safe-area edge as from the left edge.
    static let cameraTopBarInset = OFJSpace.s16
    static let cameraTopControlSize: CGFloat = 50
    static let cameraUtilityControlSize: CGFloat = 52
    static let cameraModeControlHeight: CGFloat = 72
    static let cameraZoomControlWidth: CGFloat = 280
    static let cameraZoomControlHeight: CGFloat = 58
    static let cameraShutterSize: CGFloat = 78
    static let journalBottomClearance: CGFloat = 100
    static let emptyStateTopPadding = OFJSpace.s40

    static var standardListRowInsets: EdgeInsets {
        EdgeInsets(
            top: listVerticalInset,
            leading: listHorizontalInset,
            bottom: listVerticalInset,
            trailing: listHorizontalInset
        )
    }

    static var calendarListRowInsets: EdgeInsets {
        // The strip adds its margin back inside its scroll viewport, which
        // leaves room for the selected day's shadow.
        EdgeInsets(
            top: 0,
            leading: listHorizontalInset - calendarStripMargin,
            bottom: 0,
            trailing: listHorizontalInset - calendarStripMargin
        )
    }

    static let calendarStripMargin: CGFloat = 8
    static let calendarDaySpacing: CGFloat = 4
}

/// Provider-neutral screen phases. Views can keep one stable outer container
/// while swapping only the phase content, preventing loading-to-content jumps.
enum OFJContentPhase: String, CaseIterable, Hashable {
    case loading
    case content
    case empty
    case failure
}

#if DEBUG
private struct OFJFoundationPreview: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OFJSpace.s20) {
                Text("OpenFoodJournal")
                    .font(.largeTitle.bold())

                Text("2,308")
                    .font(OFJType.nutritionDisplay)

                GlassEffectContainer(spacing: OFJSpace.s12) {
                    HStack(spacing: OFJSpace.s12) {
                        nutrientChip("P", color: OFJColor.protein)
                        nutrientChip("C", color: OFJColor.carbohydrates)
                        nutrientChip("F", color: OFJColor.fat)
                    }
                }

                ForEach(OFJContentPhase.allCases, id: \.self) { phase in
                    Label(phase.rawValue.capitalized, systemImage: symbol(for: phase))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(OFJSpace.s16)
                        .glassEffect(in: .rect(cornerRadius: OFJRadius.card))
                }
            }
            .padding(OFJSpace.s16)
        }
    }

    private func nutrientChip(_ label: String, color: Color) -> some View {
        Text(label)
            .font(OFJType.macroChip)
            .foregroundStyle(color)
            .frame(minWidth: OFJLayout.minimumHitTarget, minHeight: OFJLayout.minimumHitTarget)
            .glassEffect(.regular.tint(color.opacity(0.35)), in: .circle)
    }

    private func symbol(for phase: OFJContentPhase) -> String {
        switch phase {
        case .loading: "progress.indicator"
        case .content: "checkmark.circle"
        case .empty: "tray"
        case .failure: "exclamationmark.triangle"
        }
    }
}

#Preview("OFJ Foundations · Light") {
    OFJFoundationPreview()
        .preferredColorScheme(.light)
}

#Preview("OFJ Foundations · Dark") {
    OFJFoundationPreview()
        .preferredColorScheme(.dark)
}

#Preview("OFJ Foundations · Accessibility Type") {
    OFJFoundationPreview()
        .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
