// OpenFoodJournal — Scene-local, non-modal toast HUD above presented sheets.
// AGPL-3.0 License

import SwiftUI
import UIKit
import Observation

struct OFJToast {
    enum Icon {
        case asset(String)
        case systemName(String)

        var image: Image {
            switch self {
            case .asset(let name): Image(name)
            case .systemName(let name): Image(systemName: name)
            }
        }
    }

    struct Action {
        let label: String
        let handler: @MainActor () -> Void
    }

    let icon: Icon
    let title: String
    let message: String
    var action: Action? = nil
    var dismissible = true
}

/// The default sits above the scene's bottom safe area. An anchored toast
/// sits above a named, measured bottom bar in its own presentation (including
/// an iPad form sheet), not an assumed fixed distance from the screen bottom.
enum OFJToastPlacement: Equatable {
    case bottom
    case above(UUID)
}

enum OFJToastEndReason: Equatable {
    case dismissed, action, expired, cancelled, replaced
}

struct OFJToastLayout: Equatable {
    let leading: CGFloat
    let width: CGFloat
    let bottom: CGFloat

    static func resolve(bounds: CGRect, safeArea: UIEdgeInsets, anchor: CGRect?) -> Self? {
        let available = anchor ?? bounds.inset(by: safeArea)
        let inset = OFJSpace.s16
        let width = available.width - 2 * inset
        let lowerEdge = anchor?.minY ?? available.maxY
        // A not-yet-presented sheet may report a bar below the scene.
        // Wait for its visible geometry rather than flashing at the wrong edge.
        guard width > 0, width.isFinite, available.minX.isFinite,
              lowerEdge.isFinite, lowerEdge > bounds.minY + safeArea.top,
              lowerEdge <= bounds.maxY else { return nil }
        return Self(
            leading: available.minX - bounds.minX + inset,
            width: width,
            bottom: max(0, bounds.maxY - lowerEdge) + OFJSpace.s12
        )
    }
}

private struct OFJToastPresentation: Identifiable {
    let id = UUID()
    let toast: OFJToast
    let placement: OFJToastPlacement
    let onEnd: ((OFJToastEndReason) -> Void)?
}

@MainActor
@Observable private final class OFJToastDisplay {
    var item: OFJToastPresentation?
    var layout: OFJToastLayout?
    var accentTheme = OFJAccentTheme.defaultTheme
    var reduceMotion = false
}

/// Per WindowGroup scene, not a singleton. All presentation state lives only
/// in memory; callers own any "don't show again" feature preference.
/// Cancellation/replacement/lifecycle never count as an explicit dismissal.
@MainActor
@Observable final class OFJToastCenter {
    @ObservationIgnored private let display = OFJToastDisplay()
    @ObservationIgnored private weak var hostWindow: UIWindow?
    @ObservationIgnored private var window: OFJToastOverlayWindow?
    @ObservationIgnored private var pending: OFJToastPresentation?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var anchors: [UUID: WeakAnchor] = [:]

    private final class WeakAnchor {
        weak var view: UIView?
        init(_ view: UIView) { self.view = view }
    }

    @discardableResult
    func present(
        _ toast: OFJToast,
        placement: OFJToastPlacement = .bottom,
        onEnd: ((OFJToastEndReason) -> Void)? = nil
    ) -> UUID {
        if pending != nil { finish(.replaced) }
        let item = OFJToastPresentation(toast: toast, placement: placement, onEnd: onEnd)
        pending = item
        refreshPlacement()
        return item.id
    }

    /// End a toast tied to a departing screen/bar without recording dismissal.
    func cancel(placement: OFJToastPlacement) {
        guard pending?.placement == placement else { return }
        finish(.cancelled)
    }

    fileprivate func configure(accentTheme: OFJAccentTheme, reduceMotion: Bool) {
        display.accentTheme = accentTheme
        display.reduceMotion = reduceMotion
    }

    fileprivate func attach(to host: UIWindow) {
        if hostWindow !== host {
            if hostWindow != nil { cancelAll() }
            window?.isHidden = true
            window = nil
            hostWindow = host
        }
        refreshPlacement()
    }

    fileprivate func detach(from host: UIWindow?) {
        guard hostWindow === host || hostWindow == nil else { return }
        cancelAll()
        window?.isHidden = true
        window = nil
        hostWindow = nil
        anchors.removeAll()
    }

    fileprivate func cancelAll() {
        if pending != nil { finish(.cancelled) }
    }

    fileprivate func register(_ id: UUID, view: UIView) {
        if anchors[id]?.view !== view { anchors[id] = WeakAnchor(view) }
        if pending?.placement == .above(id) { refreshPlacement() }
    }

    fileprivate func unregister(_ id: UUID, view: UIView) {
        guard anchors[id]?.view === view else { return }
        anchors.removeValue(forKey: id)
        // A transient reconstruction of the same anchor is not a dismissal.
        // The caller also cancels on leaving its screen. Allow the rebuilt
        // anchor one main-actor turn to register before abandoning a toast.
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, self.anchors[id]?.view == nil else { return }
            self.cancel(placement: .above(id))
        }
    }

    fileprivate func refreshPlacement() {
        guard let item = pending, let host = hostWindow, let scene = host.windowScene else { return }
        let overlay = window ?? makeWindow(in: scene)
        let anchorRect: CGRect?
        switch item.placement {
        case .bottom:
            anchorRect = nil
        case .above(let id):
            guard let view = anchors[id]?.view, let source = view.window,
                  source.windowScene === scene, view.bounds.width > 0 else { return }
            // UIWindow-to-UIWindow conversion uses the real sheet position,
            // including keyboard changes, rotation and Stage Manager.
            anchorRect = overlay.convert(view.convert(view.bounds, to: source), from: source)
        }
        guard let layout = OFJToastLayout.resolve(
            bounds: overlay.bounds, safeArea: host.safeAreaInsets, anchor: anchorRect
        ) else { return }

        if display.layout != layout { display.layout = layout }
        guard display.item?.id != item.id else { return }
        withAnimation(display.reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.15)) {
            display.item = item
        }
        // Set the item's identity first: showing the window can synchronously
        // lay it out, and a second layout must not announce/start its timer again.
        overlay.isHidden = false // Never makeKeyAndVisible: leave input focus alone.
        UIAccessibility.post(notification: .announcement, argument: "\(item.toast.title). \(item.toast.message)")
        if item.toast.action == nil {
            expiry = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, self?.pending?.id == item.id else { return }
                self?.finish(.expired)
            }
        }
    }

    private func makeWindow(in scene: UIWindowScene) -> OFJToastOverlayWindow {
        let overlay = OFJToastOverlayWindow(windowScene: scene)
        overlay.frame = scene.effectiveGeometry.coordinateSpace.bounds
        overlay.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 11)
        overlay.backgroundColor = .clear
        // Retain before setting the root controller, whose first layout
        // may synchronously invoke the overlay layout callback.
        window = overlay

        let controller = UIHostingController(rootView: OFJToastOverlayRoot(
            display: display,
            onFrame: { [weak self] id, rect in
                guard self?.pending?.id == id else { return }
                self?.window?.hitRect = rect
            },
            onDismiss: { [weak self] id in
                guard self?.pending?.id == id, self?.pending?.toast.dismissible == true else { return }
                self?.finish(.dismissed)
            },
            onAction: { [weak self] id in
                guard self?.pending?.id == id, let action = self?.pending?.toast.action else { return }
                self?.finish(.action)
                action.handler()
            }
        ))
        controller.view.backgroundColor = .clear
        // The placement is already expressed in window coordinates; don't
        // add safe-area or keyboard insets a second time in SwiftUI.
        controller.safeAreaRegions = []
        overlay.rootViewController = controller
        overlay.onLayout = { [weak self] in self?.refreshPlacement() }
        return overlay
    }

    private func finish(_ reason: OFJToastEndReason) {
        guard let item = pending else { return }
        pending = nil
        expiry?.cancel()
        expiry = nil
        window?.hitRect = .null
        withAnimation(display.reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0)) {
            display.item = nil
        } completion: { [weak self] in
            guard self?.pending == nil else { return }
            self?.window?.isHidden = true
        }
        item.onEnd?(reason)
    }
}

// MARK: - SwiftUI HUD

private struct OFJToastOverlayRoot: View {
    let display: OFJToastDisplay
    let onFrame: (UUID, CGRect) -> Void
    let onDismiss: (UUID) -> Void
    let onAction: (UUID) -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if let item = display.item, let layout = display.layout {
                OFJToastCard(
                    toast: item.toast,
                    accent: display.accentTheme.accentColor,
                    onDismiss: { onDismiss(item.id) },
                    onAction: { onAction(item.id) }
                )
                .frame(width: layout.width)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .named("ofj.toast.window"))
                } action: { onFrame(item.id, $0) }
                .transition(display.reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .padding(.leading, layout.leading)
                .padding(.bottom, layout.bottom)
                .id(item.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .coordinateSpace(name: "ofj.toast.window")
        .ignoresSafeArea()
    }
}

private struct OFJToastCard: View {
    let toast: OFJToast
    let accent: Color
    let onDismiss: () -> Void
    let onAction: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var backgroundColor: Color {
        guard colorScheme == .dark else { return Color(uiColor: .systemBackground) }
        let traits = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.userInterfaceLevel = .elevated
        }
        return Color(uiColor: UIColor.secondarySystemBackground.resolvedColor(with: traits))
    }

    private var titleColor: Color {
        colorScheme == .dark ? .white : .primary
    }

    private var messageColor: Color {
        colorScheme == .dark ? .white.opacity(0.72) : .secondary
    }

    // Keep even lighter user-selected accents readable on the white HUD.
    private var iconColor: Color {
        colorScheme == .dark ? accent : accent.mix(with: .black, by: 0.4)
    }

    private var actionColor: Color {
        colorScheme == .dark ? accent.mix(with: .white, by: 0.35) : iconColor
    }

    private var dismissFill: Color {
        colorScheme == .dark ? .white.opacity(0.12) : Color(uiColor: .tertiarySystemFill)
    }

    var body: some View {
        HStack(spacing: OFJSpace.s12) {
            toast.icon.image
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: 20, height: 20)
                .foregroundStyle(iconColor)
                .frame(width: 36, height: 36)
                .background(accent.opacity(colorScheme == .dark ? 0.28 : 0.12), in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                VStack(alignment: .leading, spacing: OFJSpace.s4) {
                    Text(toast.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(titleColor)
                    Text(toast.message)
                        .font(.body)
                        .foregroundStyle(messageColor)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                if let action = toast.action {
                    Button(action.label, action: onAction)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(actionColor)
                        .frame(minHeight: OFJLayout.minimumHitTarget, alignment: .leading)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("ofj.toast.action")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if toast.dismissible {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(titleColor)
                        .frame(width: 36, height: 36)
                        .background(dismissFill, in: .rect(cornerRadius: OFJRadius.control))
                        .frame(width: OFJLayout.minimumHitTarget, height: OFJLayout.minimumHitTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss notification")
                .accessibilityIdentifier("ofj.toast.dismiss")
            }
        }
        .padding(OFJSpace.s12)
        .background(backgroundColor, in: .rect(cornerRadius: OFJRadius.card))
        .overlay {
            RoundedRectangle(cornerRadius: OFJRadius.card)
                .strokeBorder(Color(.separator), lineWidth: 1 / max(1, displayScale))
                .allowsHitTesting(false)
        }
        .contentShape(.rect(cornerRadius: OFJRadius.card))
        .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { value in
            if toast.dismissible, value.translation.height > 36,
               value.translation.height > abs(value.translation.width) {
                onDismiss()
            }
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ofj.toast")
    }

    @Environment(\.displayScale) private var displayScale
}

// MARK: - Window and placement bridge

/// Only the measured HUD accepts touches; the rest of the overlay window
/// falls through to the real app, including the presented sheet and keyboard.
private final class OFJToastOverlayWindow: UIWindow {
    var hitRect: CGRect = .null
    var onLayout: (() -> Void)?

    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard hitRect.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

private struct OFJToastProbe: UIViewRepresentable {
    let center: OFJToastCenter
    let anchorID: UUID?

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        view.toastCenter = center
        view.anchorID = anchorID
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        if view.toastCenter !== center || view.anchorID != anchorID {
            view.unregister()
            view.toastCenter = center
            view.anchorID = anchorID
        }
        view.report()
    }

    static func dismantleUIView(_ view: ProbeView, coordinator: ()) {
        view.unregister()
    }

    final class ProbeView: UIView {
        weak var toastCenter: OFJToastCenter?
        var anchorID: UUID?
        private weak var lastWindow: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { unregister() }
            else { report() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            report()
        }

        func report() {
            guard let window else { return }
            lastWindow = window
            if let anchorID {
                toastCenter?.register(anchorID, view: self)
            } else {
                toastCenter?.attach(to: window)
            }
        }

        func unregister() {
            if let anchorID { toastCenter?.unregister(anchorID, view: self) }
            else { toastCenter?.detach(from: lastWindow) }
            lastWindow = nil
        }
    }
}

private struct OFJToastHostModifier: ViewModifier {
    let accentTheme: OFJAccentTheme
    @State private var toastCenter = OFJToastCenter()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .environment(toastCenter)
            .background(OFJToastProbe(center: toastCenter, anchorID: nil)
                .allowsHitTesting(false)
                .accessibilityHidden(true))
            .onChange(of: accentTheme, initial: true) { toastCenter.configure(accentTheme: accentTheme, reduceMotion: reduceMotion) }
            .onChange(of: reduceMotion, initial: true) { toastCenter.configure(accentTheme: accentTheme, reduceMotion: reduceMotion) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { toastCenter.cancelAll() }
            }
    }
}

private struct OFJToastAnchorModifier: ViewModifier {
    let id: UUID
    @Environment(OFJToastCenter.self) private var toastCenter

    func body(content: Content) -> some View {
        content.background {
            OFJToastProbe(center: toastCenter, anchorID: id)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { _ in
                    toastCenter.refreshPlacement()
                }
        }
    }
}

extension View {
    /// Install once per actual WindowGroup scene. Children (including sheets)
    /// inherit the center. No additional window is created until needed.
    func ofjToastHost(accentTheme: OFJAccentTheme) -> some View {
        modifier(OFJToastHostModifier(accentTheme: accentTheme))
    }

    /// Attach to the entire visible bottom action bar for exact toast placement.
    func ofjToastAnchor(_ id: UUID) -> some View {
        modifier(OFJToastAnchorModifier(id: id))
    }
}
