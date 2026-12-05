// OpenFoodJournal — CursorEndModifier
// Configures shared text-field behavior at the app root.
// AGPL-3.0 License

import SwiftUI
import UIKit
import ObjectiveC

/// Installs tap-outside keyboard dismissal at the app root.
struct CursorEndModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(KeyboardDismissInstaller())
    }
}

extension View {
    func cursorAtEnd() -> some View {
        modifier(CursorEndModifier())
    }

    /// Marks an interactive control region (such as composer triggers,
    /// attachment remove badges, or anchored composer panels) so the app-root
    /// tap-outside keyboard dismisser leaves the active text input focused.
    func ofjPreservesKeyboardFocus() -> some View {
        background(KeyboardFocusPreservingProbe())
    }
}

// MARK: - Tap outside to dismiss keyboard

private struct KeyboardDismissInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> KeyboardDismissHostView {
        let view = KeyboardDismissHostView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: KeyboardDismissHostView, context: Context) {
        uiView.coordinator = context.coordinator
        uiView.installIfNeeded()
    }

    func makeCoordinator() -> KeyboardDismissCoordinator {
        KeyboardDismissCoordinator()
    }
}

private final class KeyboardDismissHostView: UIView {
    weak var coordinator: KeyboardDismissCoordinator?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        installIfNeeded()
    }

    func installIfNeeded() {
        guard let window, let coordinator else { return }
        coordinator.install(on: window)
    }
}

private final class KeyboardDismissCoordinator: NSObject, UIGestureRecognizerDelegate {
    private static var associationKey: UInt8 = 0
    private let gestureName = "OpenFoodJournal.dismissKeyboardOnTap"

    func install(on window: UIWindow) {
        guard window.gestureRecognizers?.contains(where: { $0.name == gestureName }) != true else {
            return
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboardIfNeeded(_:)))
        tap.name = gestureName
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
        objc_setAssociatedObject(
            window,
            &Self.associationKey,
            self,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // The keyboard can move a field between touch-down and recognition.
        // A tap that began in a text input must never count as an outside tap.
        if touch.view?.isInsideTextInput == true { return false }
        guard let window = touch.window else { return true }
        // Resolve at touch-down. By touch-up the composer may have installed
        // a menu and the original trigger is no longer the hit-tested view.
        if window.subviews.contains(where: { $0 is AssistantMenuDismissRegion.Shield }) {
            return false
        }
        let point = touch.location(in: window)
        return !KeyboardFocusPreservingView.probes.allObjects.contains { probe in
            guard probe.window === window else { return false }
            var ancestor: UIView? = probe
            while let view = ancestor {
                if view.isHidden || view.alpha < 0.01 { return false }
                ancestor = view.superview
            }
            return probe.bounds.contains(probe.convert(point, from: window))
        }
    }

    @objc private func dismissKeyboardIfNeeded(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              let window = recognizer.view as? UIWindow else { return }

        let location = recognizer.location(in: window)
        if let tappedView = window.hitTest(location, with: nil),
           tappedView.isInsideTextInput || tappedView.preservesKeyboardFocus {
            return
        }

        window.endEditing(true)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

private struct KeyboardFocusPreservingProbe: UIViewRepresentable {
    func makeUIView(context: Context) -> KeyboardFocusPreservingView {
        KeyboardFocusPreservingView()
    }

    func updateUIView(_ uiView: KeyboardFocusPreservingView, context: Context) {}
}

private final class KeyboardFocusPreservingView: UIView {
    static let probes = NSHashTable<KeyboardFocusPreservingView>.weakObjects()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { Self.probes.remove(self) } else { Self.probes.add(self) }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

private extension UIView {
    var isInsideTextInput: Bool {
        if self is UITextField || self is UITextView {
            return true
        }
        return superview?.isInsideTextInput ?? false
    }

    var preservesKeyboardFocus: Bool {
        if self is KeyboardFocusPreservingView {
            return true
        }
        if subviews.contains(where: { $0 is KeyboardFocusPreservingView }) {
            return true
        }
        return superview?.preservesKeyboardFocus ?? false
    }
}
