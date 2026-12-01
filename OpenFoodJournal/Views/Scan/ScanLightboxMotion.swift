// OpenFoodJournal — Lightbox scan review: metrics, motion and rules
// AGPL-3.0 License
//
// Pure values for the Preview/Debug post-capture review ("Lightbox"). Kept
// free of UIKit and view state so the capture flight, camera reveal, and
// review rules are unit-testable. See `ScanLightboxReview` for the view.

import SwiftUI
import UIKit

// MARK: - Metrics

nonisolated enum ScanLightboxMetrics {
    /// Named space shared by the camera viewfinder, the review hero, the
    /// camera reveal, and the capture flight layer.
    static let coordinateSpace = "ofj.scan.lightbox"

    static let sideInset: CGFloat = 16
    static let cardRadius: CGFloat = 34
    /// The hero is at most this tall relative to its width.
    static let cardMaximumAspect: CGFloat = 1.36
    static let pageSpacing: CGFloat = 12
    static let thumbnailSize: CGFloat = 60
    static let thumbnailRadius: CGFloat = 14
    static let stripSpacing: CGFloat = 8
    static let tileWidth: CGFloat = 72
    static let fieldHeight: CGFloat = 50
    static let primaryHeight: CGFloat = 54
    static let pillHeight: CGFloat = 44
    static let gripSize = CGSize(width: 36, height: 5)
    static let gripHitSize = CGSize(width: 96, height: 26)
    static let compactTrayWidth: CGFloat = 340
    /// Same cap as `ScanService.maxImagesPerScan` and
    /// `AssistantPhotoHandoff.maximumImages` (unit-tested to stay equal).
    static let maximumPhotos = 4

    /// The hero fills the stage's width and is at most 1.36× as tall; it
    /// shrinks with the stage (keyboard, short screens) and stays centered.
    static func cardSize(in stage: CGSize) -> CGSize {
        guard stage.width.isFinite, stage.height.isFinite, stage.width > 0, stage.height > 0 else { return .zero }
        return CGSize(width: stage.width, height: min(stage.height, stage.width * cardMaximumAspect))
    }
}

// MARK: - Capture flight

/// Shutter → review: the frozen capture travels from the full viewfinder to
/// the hero card on the measured send path, changing its crop and corner
/// radius continuously. Dimensions follow the leading channel. The path is
/// monotonic and ends on the target with no overshoot.
nonisolated enum ScanLightboxCaptureMotion {
    static let duration: TimeInterval = 0.448

    static func frame(from source: CGRect, to target: CGRect, progress: Double) -> CGRect {
        guard progress < 1 else { return target }
        let p = AssistantSendPath.progress(at: progress)
        let size = max(p.x, p.y)
        let width = lerp(source.width, target.width, size)
        let height = lerp(source.height, target.height, size)
        let centerX = lerp(source.midX, target.midX, p.x)
        let centerY = lerp(source.midY, target.midY, p.y)
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    static func cornerRadius(from source: CGFloat, to target: CGFloat, progress: Double) -> CGFloat {
        guard progress < 1 else { return target }
        let p = AssistantSendPath.progress(at: progress)
        return lerp(source, target, max(p.x, p.y))
    }

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> CGFloat {
        a + (b - a) * CGFloat(t)
    }
}

// MARK: - Camera reveal

/// Add Angle / Retake: the live camera opens through a hole that grows from
/// the control that asked for it, and closes back into it on cancel.
nonisolated enum ScanLightboxCameraReveal {
    static let openDuration: TimeInterval = 0.44
    static let closeDuration: TimeInterval = 0.30
    static let openCurve = Animation.timingCurve(0.32, 0.72, 0, 1, duration: openDuration)
    static let closeCurve = Animation.timingCurve(0.23, 1, 0.32, 1, duration: closeDuration)
    /// Camera controls are fully opaque by this fraction of the reveal.
    static let controlsFadeEnd = 0.22

    static func hole(
        origin: CGRect,
        originRadius: CGFloat,
        viewfinder: CGRect,
        progress: Double
    ) -> (rect: CGRect, radius: CGFloat) {
        let p = min(max(progress, 0), 1)
        let start = isUsable(origin)
            ? origin
            : CGRect(x: viewfinder.midX, y: viewfinder.midY, width: 0, height: 0)
        // Bleed past the viewfinder so no review edge survives a full reveal.
        let end = viewfinder.insetBy(dx: -2, dy: -2)
        let rect = CGRect(
            x: start.minX + (end.minX - start.minX) * p,
            y: start.minY + (end.minY - start.minY) * p,
            width: start.width + (end.width - start.width) * p,
            height: start.height + (end.height - start.height) * p
        )
        let radius = originRadius * (1 - p)
        return (rect, max(0, min(radius, rect.width / 2, rect.height / 2)))
    }

    /// The reveal controls and camera report frames in the sheet's named
    /// coordinate space, but a Shape draws in its own local bounds.
    static func localFrame(_ frame: CGRect, reviewFrame: CGRect, bounds: CGRect) -> CGRect {
        guard isUsable(reviewFrame) else { return frame }
        return frame.offsetBy(dx: bounds.minX - reviewFrame.minX,
                              dy: bounds.minY - reviewFrame.minY)
    }

    /// Include the review's own painted safe area even if the reported
    /// viewfinder frame is stale during a keyboard dismissal or resize.
    static func coverage(
        viewfinder: CGRect,
        reviewFrame: CGRect,
        bounds: CGRect,
        safeArea: EdgeInsets
    ) -> CGRect {
        let expanded = CGRect(
            x: bounds.minX - safeArea.leading,
            y: bounds.minY - safeArea.top,
            width: bounds.width + safeArea.leading + safeArea.trailing,
            height: bounds.height + safeArea.top + safeArea.bottom
        )
        guard isUsable(viewfinder) else { return expanded }
        return expanded.union(localFrame(viewfinder, reviewFrame: reviewFrame, bounds: bounds))
    }

    private static func isUsable(_ rect: CGRect) -> Bool {
        rect.width.isFinite && rect.height.isFinite
            && rect.minX.isFinite && rect.minY.isFinite
            && rect.width > 0 && rect.height > 0
    }

    static func controlsOpacity(progress: Double) -> Double {
        min(1, max(0, progress / controlsFadeEnd))
    }
}

/// Mask for the review: everything except the growing camera hole.
nonisolated struct ScanLightboxCameraRevealMask: Shape {
    var progress: Double
    let origin: CGRect
    let originRadius: CGFloat
    let viewfinder: CGRect
    let reviewFrame: CGRect
    let safeArea: EdgeInsets

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        // At the settled open endpoint the review contributes no pixels.
        // A measured frame can lag the real safe area; subtracting even a
        // generous viewfinder rect from an oversized outside path can leave
        // a black strip of the review backdrop under the shutter.
        guard progress < 1 else { return Path() }
        var path = Path(rect.insetBy(dx: -4_000, dy: -4_000))
        guard progress > 0 else { return path }
        let hole = ScanLightboxCameraReveal.hole(
            origin: ScanLightboxCameraReveal.localFrame(origin, reviewFrame: reviewFrame, bounds: rect),
            originRadius: originRadius,
            viewfinder: ScanLightboxCameraReveal.coverage(
                viewfinder: viewfinder,
                reviewFrame: reviewFrame,
                bounds: rect,
                safeArea: safeArea
            ),
            progress: progress
        )
        path.addRoundedRect(
            in: hole.rect,
            cornerSize: CGSize(width: hole.radius, height: hole.radius),
            style: .continuous
        )
        return path
    }
}

// MARK: - Review rules

enum ScanLightboxCameraIntent: Equatable {
    /// Append one more photo; existing photos stay.
    case addAngle
    /// Replace every photo (and the context) — only once the shutter fires.
    case retake
}

nonisolated enum ScanLightboxRules {
    static func canRemove(count: Int) -> Bool { count > 1 }

    static func canAddPhoto(count: Int) -> Bool { count < ScanLightboxMetrics.maximumPhotos }

    static func countLabel(count: Int) -> String {
        let maximum = ScanLightboxMetrics.maximumPhotos
        return count >= maximum ? "\(maximum) of \(maximum) · limit" : "\(count) of \(maximum)"
    }

    static func retakeTitle(count: Int) -> String {
        count > 1 ? "Start over" : "Retake"
    }

    static func retakeAccessibilityLabel(count: Int) -> String {
        count > 1 ? "Start over, discards \(count) photos" : "Retake photo"
    }



    static func stripTitle(mode: ScanMode) -> String {
        mode == .label ? "Photos" : "Angles"
    }

    static func addTileTitle(mode: ScanMode) -> String {
        mode == .label ? "Add photo" : "Add angle"
    }

    /// Camera chip while the camera is open over existing photos.
    static func cameraChip(
        intent: ScanLightboxCameraIntent,
        count: Int,
        mode: ScanMode
    ) -> (text: String, isWarning: Bool) {
        switch intent {
        case .addAngle:
            let noun = mode == .label ? "Photo" : "Angle"
            let next = min(count + 1, ScanLightboxMetrics.maximumPhotos)
            return ("\(noun) \(next) of \(ScanLightboxMetrics.maximumPhotos)", false)
        case .retake:
            return count > 1 ? ("Replaces all \(count) photos", true) : ("Retake photo", false)
        }
    }

    /// After removing `index`, select the photo that slid into its place
    /// (or the new last photo).
    static func selectionAfterRemoving(index: Int, remainingCount: Int) -> Int? {
        guard remainingCount > 0 else { return nil }
        return min(max(index, 0), remainingCount - 1)
    }

    /// Undo restores a photo to its original position when it still fits.
    static func restoreIndex(originalIndex: Int, currentCount: Int) -> Int? {
        guard canAddPhoto(count: currentCount) else { return nil }
        return min(max(originalIndex, 0), currentCount)
    }

    /// The system sheet's own swipe-down is the review's exit. It is held
    /// while a flight or handoff owns the photos, and while the camera is
    /// open over existing photos (its X returns to the review instead of
    /// discarding them).
    static func allowsInteractiveDismiss(
        isCaptureFlightActive: Bool,
        isPreparingHandoff: Bool,
        isCameraOpenOverPhotos: Bool
    ) -> Bool {
        !isCaptureFlightActive && !isPreparingHandoff && !isCameraOpenOverPhotos
    }

    /// Center crop of an image to the viewfinder's aspect ratio, matching
    /// `scaledToFill()` — used by the synthetic demo camera so the frozen
    /// capture is exactly what the "viewfinder" showed.
    static func aspectFillCrop(imageSize: CGSize, viewportSize: CGSize) -> CGRect {
        let full = CGRect(origin: .zero, size: imageSize)
        guard imageSize.width > 0, imageSize.height > 0,
              viewportSize.width > 0, viewportSize.height > 0
        else { return full }
        let target = viewportSize.width / viewportSize.height
        let source = imageSize.width / imageSize.height
        if source > target {
            let width = (imageSize.height * target).rounded()
            return CGRect(x: ((imageSize.width - width) / 2).rounded(), y: 0, width: width, height: imageSize.height)
        }
        let height = (imageSize.width / target).rounded()
        return CGRect(x: 0, y: ((imageSize.height - height) / 2).rounded(), width: imageSize.width, height: height)
    }
}

// MARK: - Debug demo

/// A deterministic Lightbox recording path with no camera, Photos access,
/// user data, or network:
///
///   OFJ_UI_TEST_MODE=1   (required: in-memory store, no provider calls)
///   launch argument      -ofj-scan-review-demo [interactive|autoplay]
///   or environment       OFJ_SCAN_REVIEW_DEMO=1|interactive|autoplay
///
/// The Journal opens the real scan sheet; the "camera" is a generated sample
/// meal, the shutter freezes exactly what it shows, Library adds samples, and
/// Ask Assistant runs the real staging handoff (nothing is sent). Quick
/// Analyze only closes the sheet. Nothing is compiled into Preview/Release.
enum ScanLightboxDemo {
    enum Mode: String, Equatable {
        case interactive
        case autoplay
    }

    static let launchArgument = "-ofj-scan-review-demo"
    static let environmentKey = "OFJ_SCAN_REVIEW_DEMO"

    static var isActive: Bool { mode != nil }
    /// The Journal opens the scan sheet once per launch, not on every
    /// return to the tab.
    static var didOpenScan = false

    #if DEBUG
    static let mode: Mode? = resolve(
        arguments: ProcessInfo.processInfo.arguments,
        environment: ProcessInfo.processInfo.environment
    )
    #else
    static let mode: Mode? = nil
    #endif

    static func resolve(arguments: [String], environment: [String: String]) -> Mode? {
        guard environment["OFJ_UI_TEST_MODE"] == "1" else { return nil }
        if let index = arguments.firstIndex(of: launchArgument) {
            let next = arguments.indices.contains(index + 1) ? arguments[index + 1] : ""
            return Mode(rawValue: next) ?? .interactive
        }
        if let value = environment[environmentKey] {
            if value == "1" { return .interactive }
            return Mode(rawValue: value)
        }
        return nil
    }
}
