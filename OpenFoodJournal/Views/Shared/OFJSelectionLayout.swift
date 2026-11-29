// OpenFoodJournal — iPad browse-and-edit layout (Design B)
// AGPL-3.0 License
//
// Design B gives spare iPad width to the object the person selected: a
// Journal serving beside its meal, a saved food beside its search results, a
// day beside History's calendar, a thread beside its transcript. Every
// surface asks this resolver how much room it has. The answer combines the
// device idiom with the container's *measured* width, so rotation, the
// Debug narrow-window harness and (unverified) Split View or Stage Manager
// windows all fall back the same way.
//
// iPhone always resolves to `.phone`, so its sheets and navigation are the
// established ones.

import SwiftUI
import UIKit

enum OFJPaneLayout: String, Equatable, Sendable {
    /// iPhone: established single-column behavior, sheets for editors.
    case phone
    /// iPad window too narrow for two panes: selecting pushes the editor
    /// with Back; the collection keeps its query, sort, scroll and selection.
    case compact
    /// iPad portrait or a medium window: the collection uses the full width
    /// until something is selected, then the editor pane opens beside it.
    case medium
    /// Landscape or a wide window: the editor pane is always present and
    /// offers the collection's actions when nothing is selected.
    case wide

    /// Food names, serving controls and labeled actions stop fitting side by
    /// side below this width (list ≥ 400 pt + pane ≥ 340 pt).
    static let mediumMinimumWidth: CGFloat = 740
    /// Wide enough that a persistent pane never squeezes the meal list.
    static let wideMinimumWidth: CGFloat = 1_000

    static func resolve(width: CGFloat, idiom: UIUserInterfaceIdiom) -> OFJPaneLayout {
        guard idiom == .pad else { return .phone }
        guard width.isFinite, width > 0 else { return .compact }
        if width >= wideMinimumWidth { return .wide }
        if width >= mediumMinimumWidth { return .medium }
        return .compact
    }

    var isPad: Bool { self != .phone }
    /// Two panes are possible (whether they show depends on selection).
    var allowsSidePane: Bool { self == .medium || self == .wide }
    /// Selection pushes a detail page with Back.
    var pushesDetail: Bool { self == .compact }

    /// Width given to the selected object's pane.
    func paneWidth(for containerWidth: CGFloat) -> CGFloat {
        switch self {
        case .wide: min(440, max(380, containerWidth * 0.36))
        case .medium: min(380, max(340, containerWidth * 0.44))
        case .phone, .compact: containerWidth
        }
    }
}

enum OFJSelectionMetrics {
    /// Comfortable line length for transcripts and long forms.
    static let readableWidth: CGFloat = 700
    static let assistantThreadListWidth: CGFloat = 320
    static let settingsIndexWidth: CGFloat = 380
    static let paneCornerRadius: CGFloat = 28
}

/// Measures the container and resolves the pane layout. The first frame
/// resolves `.phone`/`.compact` until a width arrives, so a phone never shows
/// a half-built tablet arrangement.
struct OFJPaneLayoutReader<Content: View>: View {
    @State private var width: CGFloat = 0
    @ViewBuilder var content: (OFJPaneLayout, CGFloat) -> Content

    var body: some View {
        let layout = OFJPaneLayout.resolve(width: width, idiom: UIDevice.current.userInterfaceIdiom)
        content(layout, width)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                if abs(newWidth - width) > 0.5 { width = newWidth }
            }
    }
}

/// The trailing editor pane: a quiet raised surface separated from the
/// collection by a hairline, like a document inspector. Content scrolls; an
/// optional bottom bar stays pinned above the keyboard.
struct OFJInspectorPane<Content: View, Bar: View>: View {
    @Environment(\.displayScale) private var displayScale
    let identifier: String
    let content: Content
    let bar: Bar

    init(identifier: String, @ViewBuilder content: () -> Content, @ViewBuilder bar: () -> Bar) {
        self.identifier = identifier
        self.content = content()
        self.bar = bar()
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .padding(.horizontal, OFJSpace.s20)
                    .padding(.top, OFJSpace.s16)
                    .padding(.bottom, OFJSpace.s24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollDismissesKeyboard(.interactively)
            bar
        }
        .background {
            Rectangle()
                .fill(.background.secondary)
                .ignoresSafeArea()
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(.separator)
                .frame(width: 1 / max(displayScale, 1))
                .ignoresSafeArea()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

extension OFJInspectorPane where Bar == EmptyView {
    init(identifier: String, @ViewBuilder content: () -> Content) {
        self.init(identifier: identifier, content: content, bar: { EmptyView() })
    }
}

/// A labeled, full-width action used in pane empty states and action rows.
struct OFJPaneActionButton: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    var shortcut: String?
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: OFJSpace.s12) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                Spacer(minLength: OFJSpace.s8)
                if let shortcut {
                    Text(shortcut)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, OFJSpace.s14)
            .frame(minHeight: 52)
            .contentShape(.rect(cornerRadius: OFJRadius.control))
        }
        .buttonStyle(.plain)
        .background(.background, in: .rect(cornerRadius: OFJRadius.control))
        .hoverEffect(.highlight)
        .accessibilityIdentifier(identifier ?? title)
    }
}

/// Marks the selected row in a collection whose object is open beside it:
/// a tinted rounded fill and leading accent bar, plus the VoiceOver selected
/// trait. Rows with an unsaved draft show a small "Edited" capsule.
struct OFJSelectedRowModifier: ViewModifier {
    let isSelected: Bool
    var hasDraft = false

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                if hasDraft {
                    Text("Edited")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, OFJSpace.s6)
                        .padding(.vertical, OFJSpace.s2)
                        .background(.orange.opacity(0.18), in: .capsule)
                        .foregroundStyle(.orange)
                        .offset(y: -2)
                        .accessibilityHidden(true)
                }
            }
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                        .fill(Color.accentColor.opacity(0.12))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(Color.accentColor)
                                .frame(width: 4)
                                .padding(.vertical, OFJSpace.s8)
                        }
                        .padding(.horizontal, -OFJSpace.s8)
                }
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityValue(hasDraft ? Text("Unsaved serving change") : Text(""))
    }
}

extension View {
    func ofjSelectedRow(_ isSelected: Bool, hasDraft: Bool = false) -> some View {
        modifier(OFJSelectedRowModifier(isSelected: isSelected, hasDraft: hasDraft))
    }
}

#if DEBUG
/// Debug-only review harness. `OFJ_IPAD_NARROW_HARNESS=1` (UI-test mode on
/// iPad) confines the app to a 390 pt compact-width canvas from launch;
/// `OFJ_IPAD_NARROW_HARNESS=toggle` starts full width and shows a labeled
/// control that narrows and widens the canvas *at runtime* without
/// relaunching, so a recording can show selection and an unsaved draft moving
/// between the side pane and a pushed page. It approximates a narrow Split
/// View or Slide Over window; it is not the system multitasking resize.
enum OFJNarrowWindowHarness {
    static let width: CGFloat = 390

    static var mode: String? {
        let environment = ProcessInfo.processInfo.environment
        guard environment["OFJ_UI_TEST_MODE"] == "1",
              UIDevice.current.userInterfaceIdiom == .pad,
              let value = environment["OFJ_IPAD_NARROW_HARNESS"], value == "1" || value == "toggle"
        else { return nil }
        return value
    }
}

struct OFJNarrowWindowHarnessModifier: ViewModifier {
    @State private var isNarrow = OFJNarrowWindowHarness.mode == "1"
    private let isActive = OFJNarrowWindowHarness.mode != nil
    private let isToggleable = OFJNarrowWindowHarness.mode == "toggle"

    func body(content: Content) -> some View {
        if isActive {
            HStack(spacing: 0) {
                content
                    .transformEnvironment(\.horizontalSizeClass) { sizeClass in
                        if isNarrow { sizeClass = .compact }
                    }
                    .frame(maxWidth: isNarrow ? OFJNarrowWindowHarness.width : .infinity)
                    .clipShape(.rect(cornerRadius: isNarrow ? 18 : 0))
                    .overlay {
                        if isNarrow {
                            RoundedRectangle(cornerRadius: 18).stroke(.separator, lineWidth: 1)
                        }
                    }
                    .padding(.vertical, isNarrow ? 8 : 0)
                if isNarrow {
                    VStack(spacing: 10) {
                        Image(systemName: "rectangle.split.2x1")
                            .font(.system(size: 34))
                        Text("Narrow window harness")
                            .font(.headline)
                        Text("\(Int(OFJNarrowWindowHarness.width)) pt compact width (Debug review only)")
                            .font(.subheadline)
                            .multilineTextAlignment(.center)
                        if isToggleable {
                            Button("Restore full width") { setNarrow(false) }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("harness.widen")
                        }
                    }
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("harness.narrow")
                }
            }
            .background(Color(.secondarySystemBackground).ignoresSafeArea())
            .overlay(alignment: .bottomLeading) {
                if isToggleable && !isNarrow {
                    Button {
                        setNarrow(true)
                    } label: {
                        Label("Harness: narrow to 390 pt", systemImage: "rectangle.compress.vertical")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .padding(.leading, 12)
                    .padding(.bottom, 6)
                    .accessibilityIdentifier("harness.narrow.toggle")
                }
            }
        } else {
            content
        }
    }

    private func setNarrow(_ narrow: Bool) {
        withAnimation(.smooth(duration: 0.45)) { isNarrow = narrow }
    }
}
#endif
