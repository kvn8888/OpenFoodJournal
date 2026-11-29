// Hosted simulator only; respond to scroll requests placed in this disposable app's container.
import UIKit

@MainActor
enum GalleryProbe {
    static let env = ProcessInfo.processInfo.environment
    static let page = env["OFJ_PAGE"] ?? "journal"
    static let dir = URL.documentsDirectory
    static var timer: Timer?
    static func install() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
            Task { @MainActor in respond() }
        }
    }

    static func respond() {
        let request = dir.appendingPathComponent("gallery-request")
        guard let action = try? String(contentsOf: request, encoding: .utf8),
              let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        try? FileManager.default.removeItem(at: request)
        func walk(_ view: UIView) -> [UIView] {
            guard !view.isHidden, view.alpha > 0.01 else { return [] }
            return [view] + view.subviews.flatMap(walk)
        }
        let views = walk(window)
        let scrolls = views.compactMap { $0 as? UIScrollView }.filter {
            $0.convert($0.bounds, to: window).intersection(window.bounds).height > window.bounds.height * 0.45 &&
            $0.contentSize.height + $0.adjustedContentInset.top + $0.adjustedContentInset.bottom > $0.bounds.height + 1
        }
        let scroll = scrolls.max { $0.convert($0.bounds, to: window).intersection(window.bounds).width <
            $1.convert($1.bounds, to: window).intersection(window.bounds).width }
        var facts: [String: Any] = ["window": [window.bounds.width,window.bounds.height], "scale": window.screen.scale, "page":page]
        if let s = scroll {
            let lo = -s.adjustedContentInset.top
            let hi = max(lo, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
            if action == "advance" {
                s.setContentOffset(CGPoint(x:s.contentOffset.x, y:min(hi,s.contentOffset.y + floor(window.bounds.height * 0.40))), animated:false)
            }
            facts["offset"] = s.contentOffset.y
            facts["max"] = hi
            facts["min"] = lo
            facts["scrollClass"] = String(describing:type(of:s))
        }
        if let data = try? JSONSerialization.data(withJSONObject:facts) {
            try? data.write(to:dir.appendingPathComponent("gallery-response"), options:.atomic)
        }
    }
}
