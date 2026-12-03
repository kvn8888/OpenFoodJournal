import SwiftUI
import UIKit

/// The native toolbar and keyboard can change the scroll view's adjusted insets.
/// Keep the nutrition card at its original position in the sheet's window.
@MainActor
final class LogFoodEditReadingPosition {
    fileprivate weak var marker: UIView?
    private var savedTop: CGFloat?
    private var restoring = false

    func remember() {
        guard let marker, let window = marker.window else { return }
        savedTop = marker.convert(.zero, to: window).y
        restoring = false
    }

    func willReturnToLogging() {
        restoring = savedTop != nil
    }

    fileprivate func restoreAfterLayout() {
        guard restoring, let savedTop else { return }
        restoring = false
        self.savedTop = nil
        // The representable updates before SwiftUI has applied the card's new frame.
        DispatchQueue.main.async { [weak marker] in
            guard let marker, let window = marker.window,
                  let scroll = sequence(first: marker, next: \.superview).first(where: { $0 is UIScrollView }) as? UIScrollView else { return }
            window.layoutIfNeeded()
            let delta = marker.convert(.zero, to: window).y - savedTop
            guard abs(delta) > 0.5 else { return }
            let minY = -scroll.adjustedContentInset.top
            let maxY = max(minY, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            let y = min(maxY, max(minY, scroll.contentOffset.y + delta))
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false)
        }
    }
}

struct LogFoodReadingMarker: UIViewRepresentable {
    let position: LogFoodEditReadingPosition
    let editing: Bool

    func makeUIView(context: Context) -> UIView {
        let marker = UIView()
        marker.isUserInteractionEnabled = false
        marker.accessibilityElementsHidden = true
        position.marker = marker
        return marker
    }

    func updateUIView(_ marker: UIView, context: Context) {
        if !editing { position.restoreAfterLayout() }
    }
}
