// OpenFoodJournal — Assistant menu presentation
// AGPL-3.0 License
import SwiftUI
import UIKit

struct AssistantModelChipAnchor: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

/// The app window also contains navigation and tab controls outside ChatView.
/// Intercept the first touch there, while leaving the visible menu interactive.
struct AssistantMenuDismissRegion: UIViewRepresentable {
    var active = true
    let dismiss: () -> Void

    func makeUIView(context: Context) -> Marker { Marker() }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.dismiss = dismiss
        marker.active = active
        marker.syncShield()
    }

    static func dismantleUIView(_ marker: Marker, coordinator: ()) {
        marker.shield.removeFromSuperview()
    }

    final class Marker: UIView {
        var active = false
        var dismiss: (() -> Void)?
        lazy var shield: Shield = {
            let control = Shield()
            control.marker = self
            control.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            control.accessibilityElementsHidden = true
            control.addAction(UIAction { [weak self] _ in self?.dismiss?() }, for: .touchUpInside)
            return control
        }()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            isUserInteractionEnabled = false
            syncShield()
        }

        func syncShield() {
            guard active, let window else {
                shield.removeFromSuperview()
                return
            }
            guard shield.superview !== window else { return }
            shield.frame = window.bounds
            window.addSubview(shield)
        }
    }

    final class Shield: UIControl {
        weak var marker: Marker?
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            guard let marker, marker.active, marker.window === window else { return false }
            let local = marker.convert(point, from: self)
            return !UIBezierPath(roundedRect: marker.bounds, cornerRadius: min(20, marker.bounds.height / 2)).contains(local)
        }
    }
}

struct AssistantAttachmentBadge: View {
    let symbol: String
    let enabled: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Image(systemName: symbol)
            .font(.subheadline.weight(.semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(enabled ? Color.primary : .secondary)
            .frame(width: 33, height: 33)
            .background(Color(white: scheme == .dark ? 0.255 : 0.90), in: Circle())
            .accessibilityHidden(true)
    }
}
