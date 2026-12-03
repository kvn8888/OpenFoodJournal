// OpenFoodJournal — iPad layout resolution (Design A: Journal and nutrition overview)
// AGPL-3.0 License
//
// Every iPad-specific arrangement in the app asks this one resolver which
// layout a container can afford. It combines the device idiom, the
// horizontal size class and the container's *measured* width, so Split View,
// Slide Over, Stage Manager windows and the tab sidebar all fall back the same
// way. iPhone (including Plus/Max landscape, which reports a regular size
// class) always resolves to `.compact`, so its navigation is unchanged.

import SwiftUI
import UIKit

enum OFJTabletLayout: String, Equatable, Sendable {
    /// iPhone, or an iPad window too narrow for more than one column.
    case compact
    /// iPad portrait or a medium window: one column with a wider overview band.
    case stacked
    /// Full-width landscape (or a large portrait canvas): primary + overview columns.
    case split

    /// Below this, a second column would squeeze food names and serving text.
    static let stackedMinimumWidth: CGFloat = 640
    /// Meals need ~480 pt and the overview ~340 pt plus gutters.
    static let splitMinimumWidth: CGFloat = 900

    static func resolve(
        width: CGFloat,
        horizontalSizeClass: UserInterfaceSizeClass?,
        idiom: UIUserInterfaceIdiom
    ) -> OFJTabletLayout {
        guard idiom == .pad, horizontalSizeClass == .regular, width.isFinite, width > 0 else {
            return .compact
        }
        if width >= splitMinimumWidth { return .split }
        if width >= stackedMinimumWidth { return .stacked }
        return .compact
    }

    var isTablet: Bool { self != .compact }
}

enum OFJTabletMetrics {
    /// Comfortable line length for transcripts and forms on a wide canvas.
    static let readableWidth: CGFloat = 720
    static let overviewColumnWidth: CGFloat = 372
    static let columnGutter: CGFloat = 20
    static func usesColumnHistory(in window: CGSize) -> Bool {
        let shortSide = min(window.width, window.height)
        let longSide = max(window.width, window.height)
        return shortSide > 0 && longSide.isFinite && shortSide / longSide >= 0.63
    }

    /// Leave at least 400 points for the transcript when the column is pinned.
    static func assistantColumnWidth(availableWidth: CGFloat) -> CGFloat {
        guard availableWidth >= 600 else { return 0 }
        return min(300, (availableWidth / 3).rounded(.down))
    }

    static let foodBankPreviewWidth: CGFloat = 400
    static let historySideWidth: CGFloat = 430
    static let onboardingRailWidth: CGFloat = 280
}

/// Reads the container width once per layout pass and resolves the layout.
/// The initial value is `.compact`, which is also the iPhone layout, so the
/// first frame never shows a half-built tablet arrangement on a phone.
struct OFJTabletLayoutReader<Content: View>: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var width: CGFloat = 0
    @ViewBuilder var content: (OFJTabletLayout, CGFloat) -> Content

    var body: some View {
        let layout = OFJTabletLayout.resolve(
            width: width,
            horizontalSizeClass: horizontalSizeClass,
            idiom: UIDevice.current.userInterfaceIdiom
        )
        content(layout, width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(newWidth - width) > 0.5 { width = newWidth }
            }
    }
}

#if DEBUG
/// Debug-only review harness: `OFJ_IPAD_NARROW_HARNESS=1` in UI-test mode
/// confines the whole app to a 390 pt compact-width canvas inside the iPad
/// simulator. It approximates a narrow Split View/Slide Over window for
/// recordings; it is not the system multitasking resize itself.
enum OFJNarrowWindowHarness {
    static let width: CGFloat = 390
    static var isActive: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["OFJ_UI_TEST_MODE"] == "1" && environment["OFJ_IPAD_NARROW_HARNESS"] == "1"
            && UIDevice.current.userInterfaceIdiom == .pad
    }
}

struct OFJNarrowWindowHarnessModifier: ViewModifier {
    func body(content: Content) -> some View {
        if OFJNarrowWindowHarness.isActive {
            HStack(spacing: 0) {
                content
                    .environment(\.horizontalSizeClass, .compact)
                    .frame(width: OFJNarrowWindowHarness.width)
                    .clipShape(.rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(.separator, lineWidth: 1))
                    .padding(.vertical, 8)
                VStack(spacing: 10) {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 34, weight: .regular))
                    Text("Narrow window harness")
                        .font(.headline)
                    Text("\(Int(OFJNarrowWindowHarness.width)) pt compact width (Debug review only)")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.secondarySystemBackground))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("harness.narrow")
            }
            .background(Color(.secondarySystemBackground).ignoresSafeArea())
        } else {
            content
        }
    }
}
#endif
