import Observation
import SwiftUI

/// The scroll observer writes only this value. Card layout and food data do
/// not depend on it; the small pinned/toolbar motion views read it instead.
@MainActor
@Observable
final class LogFoodHeaderScrollState {
    private(set) var offset: CGFloat = 0
    private(set) var showsToolbarIdentity = false

    func update(offset: CGFloat, updatesLoggingTitle: Bool = true) {
        self.offset = offset
        guard updatesLoggingTitle else { return }
        let visible = offset > 1
        if showsToolbarIdentity != visible { showsToolbarIdentity = visible }
    }
}

enum LogFoodHeaderMotion {
    static func titleProgress(offset: CGFloat) -> CGFloat {
        min(1, max(0, offset / (OFJSpace.s40 + OFJSpace.s24)))
    }

    static func artScale(offset: CGFloat, artHeight: CGFloat) -> CGFloat {
        guard artHeight > 0 else { return 1 }
        return 1 + max(0, -offset) * 0.8 / artHeight
    }

    static func controlsOffset(offset: CGFloat) -> CGFloat {
        max(0, -offset) * 0.5
    }

    static func controlsOpacity(offset: CGFloat) -> CGFloat {
        // The trailing controls disappear before the glass macro card
        // reaches the stepper. Their plain unit label may fade sooner.
        1 - min(1, max(0, offset / OFJSpace.s40))
    }
}

struct LogFoodPinnedNameMotion: ViewModifier {
    let scroll: LogFoodHeaderScrollState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let progress = LogFoodHeaderMotion.titleProgress(offset: scroll.offset)
        content
            .opacity(Double(1 - progress))
            .scaleEffect(reduceMotion ? 1 : 1 - progress * 0.12, anchor: .center)
    }
}

struct LogFoodArtScrollMotion: ViewModifier {
    let scroll: LogFoodHeaderScrollState
    let expanded: Bool
    let artHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(expanded && !reduceMotion ? LogFoodHeaderMotion.artScale(offset: scroll.offset, artHeight: artHeight) : 1, anchor: .top)
            .offset(y: expanded ? 0 : -scroll.offset)
    }
}

struct LogFoodPinnedControlsMotion: ViewModifier {
    let scroll: LogFoodHeaderScrollState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let opacity = LogFoodHeaderMotion.controlsOpacity(offset: scroll.offset)
        content
            .offset(y: reduceMotion ? 0 : LogFoodHeaderMotion.controlsOffset(offset: scroll.offset))
            .opacity(Double(opacity))
            .allowsHitTesting(opacity > 0.5)
            .accessibilityHidden(opacity <= 0.5)
    }
}

struct LogFoodToolbarIdentity: View {
    let name: String
    let brand: String?
    let scroll: LogFoodHeaderScrollState

    var body: some View {
        let progress = LogFoodHeaderMotion.titleProgress(offset: scroll.offset)
        // Navigation supplies the brand subtitle. Leaving the headline mounted
        // gives the navigation bar a stable principal item across a change of title visibility.
        Text(name)
            .font(.headline)
            .lineLimit(1)
            .truncationMode(.tail)
            .opacity(Double(progress))
            .accessibilityValue(brand ?? "")
            .accessibilityIdentifier("log-food.collapsed-title")
            .accessibilityHidden(progress < 0.5)
    }
}
