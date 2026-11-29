// OpenFoodJournal — Assistant composer choreography math
// AGPL-3.0 License
//
// Pure geometry and timing for the Preview/Debug Assistant composer:
//   • the `+` control growing into the attachment panel (one surface, one
//     spring value),
//   • the measured send path that carries draft photos and text from the
//     composer to their transcript destinations,
//   • portrait-aware tile and sent-photo sizing.
// Nothing here touches UIKit state, so every rule is unit-testable.

import SwiftUI
import ImageIO

// MARK: - Feature gate

/// The motion composer (compact/expanded surface, morphing `+` panel, in-app
/// camera, shared-element sends) ships to OFJ Dev and OFJ Preview first.
/// Release keeps the established composer until the Preview lane signs off.
enum AssistantComposerMotionFeature {
    static func isEnabled(in environment: OFJBuildEnvironment? = nil) -> Bool {
        (environment ?? .current) != .release
    }
}

// MARK: - Layout metrics

nonisolated enum AssistantMotionComposerMetrics {
    /// Compact resting composer: one row, pill shaped.
    static let compactHeight: CGFloat = 52
    static let compactRadius: CGFloat = 26
    static let expandedRadius: CGFloat = 22
    static let controlSize: CGFloat = 40
    static let expandedAddSize: CGFloat = 38
    static let rowSpacing: CGFloat = 4

    /// Space under the composer: roomier above the tab bar at rest, tight
    /// above the keyboard so the field stays close to the keys.
    static let restingBottomGap: CGFloat = 12
    static let keyboardBottomGap: CGFloat = 4

    /// Draft tiles are portrait-first (3:4) because phone captures are.
    static let tileHeight: CGFloat = 136
    static let tileMinimumAspect: CGFloat = 0.75
    static let tileMaximumAspect: CGFloat = 1.0
    static let tileRadius: CGFloat = 15

    /// Sent photos keep their own aspect within these bounds.
    static let sentPhotoHeight: CGFloat = 160
    static let sentPhotoMinimumWidth: CGFloat = 96
    static let sentPhotoMaximumWidth: CGFloat = 220
    static let sentPhotoRadius: CGFloat = 14

    static let panelWidth: CGFloat = 274
    static let panelRadius: CGFloat = 42
    static let cameraRadius: CGFloat = 34
}

// MARK: - Image geometry

nonisolated enum AssistantImageGeometry {
    /// Oriented pixel size read from the image header without decoding it.
    static func pixelSize(of data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        // EXIF orientations 5–8 rotate by 90°, swapping the displayed axes.
        return (5...8).contains(orientation)
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
    }

    /// Draft tile: fixed height, width follows the photo but is clamped to
    /// portrait..square so landscape photos do not crowd the strip.
    static func tileSize(for pixelSize: CGSize?) -> CGSize {
        typealias M = AssistantMotionComposerMetrics
        let aspect = aspectRatio(pixelSize) ?? M.tileMinimumAspect
        let clamped = min(max(aspect, M.tileMinimumAspect), M.tileMaximumAspect)
        return CGSize(width: (M.tileHeight * clamped).rounded(), height: M.tileHeight)
    }

    /// Sent photo: the photo's own aspect at a fixed height; extreme shapes
    /// are cropped (aspect-fill) to the width bounds.
    static func sentPhotoSize(for pixelSize: CGSize?) -> CGSize {
        typealias M = AssistantMotionComposerMetrics
        let aspect = aspectRatio(pixelSize) ?? 0.75
        let width = min(max(M.sentPhotoHeight * aspect, M.sentPhotoMinimumWidth), M.sentPhotoMaximumWidth)
        return CGSize(width: width.rounded(), height: M.sentPhotoHeight)
    }

    private static func aspectRatio(_ size: CGSize?) -> CGFloat? {
        guard let size, size.width > 0, size.height > 0,
              size.width.isFinite, size.height.isFinite else { return nil }
        return size.width / size.height
    }
}

// MARK: - Send path

/// Reference-derived send trajectory. Samples of a feature on the outgoing
/// image, normalized independently for X and Y: horizontal progress leads
/// (≈80% at the first quarter) while vertical progress settles later (≈35%),
/// and both are nearly done by the halfway mark (≈99% vs ≈87%).
nonisolated enum AssistantSendPath {
    static let duration: TimeInterval = 0.5

    /// (time, x progress, y progress), each normalized 0…1.
    static let samples: [(t: Double, x: Double, y: Double)] = [
        (0.0, 0.0, 0.0), (0.0312, 0.004, 0.0), (0.0625, 0.012, 0.0), (0.0938, 0.02, 0.0),
        (0.125, 0.1722, 0.0157), (0.1562, 0.3939, 0.0815), (0.1875, 0.5607, 0.1661),
        (0.2188, 0.7063, 0.2429), (0.25, 0.8037, 0.3542), (0.2812, 0.8705, 0.4639),
        (0.3125, 0.9172, 0.5674), (0.3438, 0.9453, 0.652), (0.375, 0.964, 0.721),
        (0.4062, 0.976, 0.7774), (0.4375, 0.9826, 0.815), (0.4688, 0.9866, 0.8495),
        (0.5, 0.9907, 0.8746), (0.5312, 0.9947, 0.8997), (0.5625, 0.9947, 0.9154),
        (0.5938, 0.996, 0.931), (0.625, 0.9973, 0.9436), (0.6562, 0.9973, 0.9498),
        (0.6875, 0.9973, 0.9624), (0.7188, 0.9973, 0.9687), (0.75, 0.9987, 0.9749),
        (0.7812, 0.9987, 0.9781), (0.8125, 0.9987, 0.9843), (0.8438, 0.9987, 0.9875),
        (0.875, 0.9987, 0.9906), (0.9062, 1.0, 0.9937), (0.9375, 1.0, 0.9937),
        (0.9688, 1.0, 0.9969), (1.0, 1.0, 1.0),
    ]

    /// Piecewise-linear interpolation of the sampled path at normalized time.
    static func progress(at time: Double) -> (x: Double, y: Double) {
        guard time.isFinite else { return (1, 1) }
        let t = min(max(time, 0), 1)
        guard t > 0 else { return (0, 0) }
        guard t < 1 else { return (1, 1) }
        // Samples are evenly spaced at 1/32; find the bracketing pair.
        var upper = 1
        while upper < samples.count - 1, samples[upper].t < t { upper += 1 }
        let a = samples[upper - 1], b = samples[upper]
        let span = b.t - a.t
        let f = span > 0 ? (t - a.t) / span : 1
        return (a.x + (b.x - a.x) * f, a.y + (b.y - a.y) * f)
    }

    /// Slope of the sampled path (progress per unit of normalized time) on
    /// the segment containing `time`. Matches `progress(at:)`'s bracketing,
    /// so a segment's slope is also the velocity arriving at its end sample.
    static func slope(at time: Double) -> (x: Double, y: Double) {
        guard time.isFinite, time > 0, time < 1 else { return (0, 0) }
        var upper = 1
        while upper < samples.count - 1, samples[upper].t < time { upper += 1 }
        let a = samples[upper - 1], b = samples[upper]
        let span = b.t - a.t
        guard span > 0 else { return (0, 0) }
        return ((b.x - a.x) / span, (b.y - a.y) / span)
    }

    /// Frame of a travelling element. Its center follows the measured path
    /// toward the (possibly moving) destination; when `scalesToTarget` its
    /// size follows the vertical progress so a draft tile becomes the sent
    /// photo exactly as it lands.
    static func frame(
        from source: CGRect,
        to target: CGRect,
        at time: Double,
        scalesToTarget: Bool
    ) -> CGRect {
        let p = progress(at: time)
        let width = scalesToTarget ? source.width + (target.width - source.width) * p.y : source.width
        let height = scalesToTarget ? source.height + (target.height - source.height) * p.y : source.height
        let centerX = source.midX + (target.midX - source.midX) * p.x
        let centerY = source.midY + (target.midY - source.midY) * p.y
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    /// Corner radius follows the same vertical progress as the size.
    static func cornerRadius(from source: CGFloat, to target: CGFloat, at time: Double) -> CGFloat {
        source + (target - source) * progress(at: time).y
    }

    /// The outgoing text bubble's fill arrives late so the text reads as
    /// travelling into it rather than carrying a box across the screen.
    static func bubbleFillOpacity(at time: Double) -> Double {
        AssistantMorphCurve.smooth(0.7, 1, time)
    }
}

// MARK: - `+` → attachment panel morph

/// Smoothstep helpers shared by the morph and the send path.
nonisolated enum AssistantMorphCurve {
    static func clamp(_ value: Double, _ lower: Double = 0, _ upper: Double = 1) -> Double {
        min(upper, max(lower, value))
    }

    // At rest the trigger is ink on the composer's glass. The panel
    // acquires its own material as it separates from that surface.
    static func menuGlassOpacity(at progress: Double) -> Double {
        smooth(0, 0.5, progress)
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    static func smooth(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 != edge0 else { return x >= edge1 ? 1 : 0 }
        let t = clamp((x - edge0) / (edge1 - edge0))
        return t * t * (3 - 2 * t)
    }
}

/// One spring value `p` drives the whole surface: 0 is the `+` control's
/// measured bounds and 1 is the panel's bounds. Rect, radius, fill, glyph,
/// and content are pure functions of `p`, so retargeting the spring mid-flight
/// (reverse, re-open) carries position and velocity over with no jump.
nonisolated struct AssistantAttachmentMorphGeometry: Equatable {
    let from: CGRect
    let to: CGRect
    let contentSize: CGSize

    static let openSpring = Animation.spring(response: 0.34, dampingFraction: 0.78)
    static let closeSpring = Animation.spring(response: 0.27, dampingFraction: 1)
    /// Rows accept touches only once the panel is mostly formed and opening.
    static let interactiveThreshold = 0.6

    /// Panel: leading edge just outside the `+`, bottom edge just below it,
    /// so the surface grows up and to the right from the control.
    init(addButton: CGRect, contentSize: CGSize, horizontalLimit: CGFloat? = nil) {
        from = addButton
        self.contentSize = contentSize
        var x = max(-5, addButton.minX - 8)
        if let horizontalLimit, x + contentSize.width > horizontalLimit {
            x = max(0, horizontalLimit - contentSize.width)
        }
        let bottom = addButton.maxY + 8
        to = CGRect(x: x, y: bottom - contentSize.height, width: contentSize.width, height: contentSize.height)
    }

    /// Position may overshoot with the spring; size never shrinks below the
    /// control so the surface cannot invert.
    func rect(at p: Double) -> CGRect {
        let x = AssistantMorphCurve.lerp(from.minX, to.minX, p)
        let y = AssistantMorphCurve.lerp(from.minY, to.minY, p)
        let w = max(from.width, AssistantMorphCurve.lerp(from.width, to.width, p))
        let h = max(from.height, AssistantMorphCurve.lerp(from.height, to.height, p))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func cornerRadius(at p: Double) -> CGFloat {
        let rect = rect(at: p)
        let start = min(from.width, from.height) / 2
        let radius = AssistantMorphCurve.lerp(start, AssistantMotionComposerMetrics.panelRadius, AssistantMorphCurve.clamp(p))
        return min(radius, rect.width / 2, rect.height / 2)
    }

    /// The `+` glyph stays pinned where the button was, turns and dissolves
    /// as the panel grows around it.
    func glyphRotationDegrees(at p: Double) -> Double { 45 * AssistantMorphCurve.smooth(0, 0.5, AssistantMorphCurve.clamp(p)) }
    func glyphScale(at p: Double) -> Double { 1 - 0.35 * AssistantMorphCurve.smooth(0, 0.4, AssistantMorphCurve.clamp(p)) }
    func glyphOpacity(at p: Double) -> Double { 1 - AssistantMorphCurve.smooth(0, 0.3, AssistantMorphCurve.clamp(p)) }

    /// Glyph center in the surface's local coordinates.
    func glyphCenter(at p: Double) -> CGPoint {
        let rect = rect(at: p)
        return CGPoint(x: from.midX - rect.minX, y: from.midY - rect.minY)
    }

    /// Content is laid out at final size and scales with the surface from
    /// its bottom-leading corner.
    func contentScale(at p: Double) -> Double {
        let rect = rect(at: p)
        guard contentSize.width > 0, contentSize.height > 0 else { return 1 }
        let scale = min(rect.width / contentSize.width, rect.height / contentSize.height)
        return AssistantMorphCurve.clamp(scale, 0.45, 1)
    }

    /// Rows nearest the `+` (the bottom row) reveal first.
    func rowOpacity(index: Int, count: Int, at p: Double) -> Double {
        let k = Double(max(0, count - 1 - index))
        return AssistantMorphCurve.smooth(0.3 + 0.07 * k, 0.72 + 0.07 * k, AssistantMorphCurve.clamp(p))
    }

    static func isInteractive(target: Double, progress: Double) -> Bool {
        target >= 1 && progress > interactiveThreshold
    }
}

// MARK: - Camera reveal

/// The panel surface keeps growing into the camera card. The reveal clip is
/// interpolated between the panel's current rect and the card's bounds.
nonisolated enum AssistantCameraReveal {
    static let openDuration: TimeInterval = 0.30
    static let closeDuration: TimeInterval = 0.175
    static let contractDuration: TimeInterval = AssistantSendPath.duration
    static let openCurve = Animation.timingCurve(0.32, 0.72, 0, 1, duration: openDuration)

    static func clipRect(origin: CGRect, card: CGRect, progress: Double) -> CGRect {
        let p = AssistantMorphCurve.clamp(progress)
        return CGRect(
            x: AssistantMorphCurve.lerp(origin.minX, card.minX, p),
            y: AssistantMorphCurve.lerp(origin.minY, card.minY, p),
            width: AssistantMorphCurve.lerp(origin.width, card.width, p),
            height: AssistantMorphCurve.lerp(origin.height, card.height, p)
        )
    }

    /// Use the same axis-specific trajectory as message sends. For a large
    /// camera card moving toward the leading edge, shrink with X rather than
    /// Y so its left and right edges remain between their endpoint positions
    /// instead of letting the still-large image travel offscreen.
    static func contractFrame(from source: CGRect, to target: CGRect, at time: Double) -> CGRect {
        let p = AssistantSendPath.progress(at: time)
        let width = AssistantMorphCurve.lerp(source.width, target.width, p.x)
        let height = AssistantMorphCurve.lerp(source.height, target.height, p.x)
        let centerX = AssistantMorphCurve.lerp(source.midX, target.midX, p.x)
        let centerY = AssistantMorphCurve.lerp(source.midY, target.midY, p.y)
        return CGRect(x: centerX - width / 2, y: centerY - height / 2, width: width, height: height)
    }

    static func contractRadius(from source: CGFloat, to target: CGFloat, at time: Double) -> CGFloat {
        AssistantMorphCurve.lerp(source, target, AssistantSendPath.progress(at: time).x)
    }

    /// Card: 3:4 like the capture and the draft tile, so the frozen frame
    /// contracts into the tile without changing its crop.
    static func cardFrame(in bounds: CGRect, bottomInset: CGFloat) -> CGRect {
        let width = max(0, bounds.width - 24)
        let maxHeight = max(0, bounds.height - bottomInset - 120)
        let height = min(width * 4 / 3, maxHeight)
        let fittedWidth = min(width, height * 3 / 4)
        return CGRect(
            x: bounds.midX - fittedWidth / 2,
            y: bounds.maxY - bottomInset - height,
            width: fittedWidth,
            height: height
        )
    }
}
