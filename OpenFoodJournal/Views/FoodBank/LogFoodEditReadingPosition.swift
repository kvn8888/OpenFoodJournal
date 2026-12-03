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
        savedTop = marker.convert(CGPoint.zero, to: window).y
        probe("remember")
        restoring = false
    }

    func willReturnToLogging() {
        restoring = savedTop != nil
        probe("willReturn")
    }

    fileprivate func restoreAfterLayout() {
        guard restoring, let savedTop else { return }
        probe("representable")
        restoring = false
        self.savedTop = nil
        // The representable updates before SwiftUI has applied the card's new frame.
        DispatchQueue.main.async { [weak marker] in
            self.probe("nextRunLoop")
            for delay in [0.08, 0.2, 0.5, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.probe("later_\(delay)") }
            }
            guard let marker, let window = marker.window,
                  let scroll = sequence(first: marker, next: \.superview).first(where: { $0 is UIScrollView }) as? UIScrollView else { return }
            window.layoutIfNeeded()
            let delta = marker.convert(CGPoint.zero, to: window).y - savedTop
            guard abs(delta) > 0.5 else { return }
            let minY = -scroll.adjustedContentInset.top
            let maxY = max(minY, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            let y = min(maxY, max(minY, scroll.contentOffset.y + delta))
            print("OFJREAD request saved=\(savedTop) delta=\(delta) min=\(minY) max=\(maxY) y=\(y)")
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: false)
            self.probe("justSet")
        }
    }
    func probe(_ event: String) {
        guard ProcessInfo.processInfo.environment["OFJ_FIXTURE_LOG_FOOD_PASS2"] == "1" else { return }
        guard let marker, let window = marker.window else { print("OFJREAD missing marker or window ", event); return }
        let ancestors = Array(sequence(first: marker, next: \.superview))
        let native = ancestors.compactMap { $0 as? UIScrollView }
        let frames = native.map { "origin=\($0.convert(CGPoint.zero,to:window)) bounds=\($0.bounds) offset=\($0.contentOffset) insets=\($0.adjustedContentInset) content=\($0.contentSize)" }
        print("OFJREAD", event, "screen", marker.convert(CGPoint.zero,to:window), "frame", marker.bounds, "saved", String(describing:savedTop), "scrollers", frames)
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
