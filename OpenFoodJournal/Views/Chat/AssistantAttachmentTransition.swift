// OpenFoodJournal — Scan/camera → Assistant composer shared-element transition
// AGPL-3.0 License
//
// Photos "lift" off their source surface into their own pass-through UIWindow
// above the app (a SwiftUI overlay would sit underneath a sheet that is
// animating away), survive the sheet's dismissal and the tab switch, then fly
// into their real attachment tiles in the Assistant composer:
//
//   • `.momentum` — the Lightbox scan review. The selected hero and every
//     other visible angle leave on the measured send path and hand their
//     position *and velocity* to physical springs, so the landing rebound is
//     the photo's own momentum (`AssistantMomentumLanding`).
//   • `.contract` — the composer camera. The frozen card contracts into its
//     tile on the measured path and stops without overshoot.
//
// Visual state is never the source of truth: the attachments are already in
// the composer before any flight starts, so a cancelled, timed-out, rotated,
// or reduced-motion transition only skips decoration — it cannot lose a photo.

import SwiftUI
import UIKit
import QuartzCore
import Observation

// MARK: - Geometry plan

enum AssistantTransitionAnchorKey: Hashable {
    /// The Lightbox review's hero card (the selected photo).
    case scanSource
    /// A Lightbox review thumbnail for one captured photo.
    case scanPhoto(UUID)
    /// The in-composer camera card; its frozen frame contracts into a tile.
    case cameraCapture
    case composerAttachment(UUID)
}

/// One photo to lift into the transition layer.
struct AssistantTransitionFlightSource {
    /// The composer attachment this copy lands on.
    let attachmentID: UUID
    /// Upright image (CALayer ignores `UIImage.imageOrientation`).
    let snapshot: UIImage
    let anchor: AssistantTransitionAnchorKey
    let cornerRadius: CGFloat
}

/// Pure geometry for one flight. Kept free of UIKit state so the fallback
/// rules (reduce motion, missing, degenerate or off-screen frames) are
/// unit-testable.
struct AssistantAttachmentFlightPlan: Equatable {
    enum Style: Equatable {
        /// Animate the layered snapshot from source to target.
        case flight
        /// Skip the flight; the real tile simply appears.
        case crossfade
    }

    enum Motion: Equatable {
        /// Lightbox scan handoff: measured launch, then a momentum spring
        /// that may carry the photo through its tile and back.
        case momentum
        /// Camera capture: the frozen preview contracts into the tile along
        /// the axis-specific send trajectory, keeping its crop.
        case contract
    }

    let style: Style
    let source: CGRect
    let target: CGRect
    let duration: TimeInterval
    var motion: Motion = .momentum

    static let crossfadeOnly = AssistantAttachmentFlightPlan(
        style: .crossfade, source: .zero, target: .zero, duration: 0
    )

    /// Lightbox handoff. The destination must be fully visible: a tile
    /// scrolled out of the composer strip is revealed without a flight
    /// rather than flown to a clipped position.
    static func momentum(
        source: CGRect?,
        target: CGRect?,
        container: CGRect,
        reduceMotion: Bool
    ) -> AssistantAttachmentFlightPlan {
        guard !reduceMotion,
              let source, let target,
              isUsable(source), isUsable(target), isUsable(container),
              container.intersects(source),
              container.insetBy(dx: -2, dy: -2).contains(target)
        else { return .crossfadeOnly }
        return AssistantAttachmentFlightPlan(
            style: .flight,
            source: source,
            target: target,
            duration: AssistantMomentumLanding.duration(from: source, to: target),
            motion: .momentum
        )
    }

    /// Axis-specific contraction used by the composer camera. The same
    /// fallbacks apply as for `momentum`, except partially visible targets.
    static func contraction(
        source: CGRect?,
        target: CGRect?,
        container: CGRect,
        reduceMotion: Bool
    ) -> AssistantAttachmentFlightPlan {
        guard !reduceMotion,
              let source, let target,
              isUsable(source), isUsable(target), isUsable(container),
              container.intersects(source), container.intersects(target)
        else { return .crossfadeOnly }
        return AssistantAttachmentFlightPlan(
            style: .flight,
            source: source,
            target: target,
            duration: AssistantCameraReveal.contractDuration,
            motion: .contract
        )
    }

    static func isUsable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite
            && rect.origin.x.isFinite && rect.origin.y.isFinite
            && rect.width.isFinite && rect.height.isFinite
            && rect.width >= 4 && rect.height >= 4
    }

    /// Two consecutive reads within tolerance mean layout (tab switch,
    /// composer expansion, keyboard) has settled and the target is real.
    static func isStable(_ previous: CGRect?, _ current: CGRect?, tolerance: CGFloat = 0.5) -> Bool {
        guard let previous, let current, isUsable(previous), isUsable(current) else { return false }
        return abs(previous.minX - current.minX) <= tolerance
            && abs(previous.minY - current.minY) <= tolerance
            && abs(previous.width - current.width) <= tolerance
            && abs(previous.height - current.height) <= tolerance
    }

    /// Sampled keyframes for the plan: one rect and corner radius per key
    /// time (normalized 0…1). Both motions end exactly on the target.
    func keyframes(
        sourceRadius: CGFloat,
        targetRadius: CGFloat
    ) -> (keyTimes: [Double], frames: [CGRect], radii: [CGFloat]) {
        switch motion {
        case .contract:
            let times = AssistantSendPath.samples.map(\.t)
            return (
                times,
                times.map { AssistantCameraReveal.contractFrame(from: source, to: target, at: $0) },
                times.map { AssistantCameraReveal.contractRadius(from: sourceRadius, to: targetRadius, at: $0) }
            )
        case .momentum:
            let times = AssistantMomentumLanding.keyTimes(duration: duration)
            return (
                times.map { duration > 0 ? $0 / duration : 1 },
                times.map { AssistantMomentumLanding.frame(from: source, to: target, at: $0, duration: duration) },
                times.map {
                    AssistantMomentumLanding.cornerRadius(
                        from: sourceRadius, to: targetRadius, at: $0, duration: duration
                    )
                }
            )
        }
    }
}

// MARK: - Coordinator

/// Owns one in-flight shared-element handoff at a time (one or more photos).
///
/// Lifecycle: `stage` (source screen, before its sheet or camera goes away)
/// → `land` (composer, after attachments are already staged) → flight →
/// reveal. Any step may fall back to `.idle` without affecting the
/// attachments.
@MainActor
@Observable
final class AssistantAttachmentTransitionCoordinator {
    enum Phase: Equatable {
        case idle
        case staged(handoffID: UUID)
        case landing(handoffID: UUID)
        case flying(handoffID: UUID)

        var handoffID: UUID? {
            switch self {
            case .idle: nil
            case .staged(let id), .landing(let id), .flying(let id): id
            }
        }
    }

    private(set) var phase: Phase = .idle
    /// Composer tiles hidden while their layered copy is in the air, so the
    /// user sees one photo, not two. Each tile is revealed the moment its
    /// own copy arrives.
    private(set) var concealedAttachmentIDs: Set<UUID> = []

    /// Upper bound between staging and the composer accepting the handoff.
    static let stagingTimeout: Duration = .seconds(2.5)
    /// Upper bound for the composer targets to report settled frames.
    static let landingTimeout: Duration = .milliseconds(1400)

    @ObservationIgnored var reduceMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    /// Corner radius of the composer's tiles; the motion composer uses
    /// larger portrait tiles than the established strip.
    @ObservationIgnored var landingCornerRadius: CGFloat = AssistantComposerAttachmentMetrics.cornerRadius
    @ObservationIgnored private var motion: AssistantAttachmentFlightPlan.Motion = .momentum
    @ObservationIgnored private var anchors: [AssistantTransitionAnchorKey: WeakAnchor] = [:]
    @ObservationIgnored private var overlay: AssistantTransitionOverlay?
    @ObservationIgnored private var pieces: [Piece] = []
    @ObservationIgnored private var stagingTimeoutTask: Task<Void, Never>?
    @ObservationIgnored private var landingTask: Task<Void, Never>?

    private struct WeakAnchor {
        weak var view: UIView?
    }

    /// One lifted copy. A camera capture is staged before its attachment
    /// exists in the composer, so its ID is bound by `land(handoffID:on:)`.
    private struct Piece {
        let id = UUID()
        var attachmentID: UUID?
        let layer: AssistantTransitionPiece
    }

    func conceals(_ attachmentID: UUID) -> Bool {
        concealedAttachmentIDs.contains(attachmentID)
    }

    // MARK: Anchors

    func register(_ view: UIView, for key: AssistantTransitionAnchorKey) {
        anchors[key] = WeakAnchor(view: view)
    }

    func unregister(_ view: UIView, for key: AssistantTransitionAnchorKey) {
        // A recycled tile may already have re-registered a new view.
        guard anchors[key]?.view === view || anchors[key]?.view == nil else { return }
        anchors[key] = nil
    }

    // MARK: Lifecycle

    /// Freezes each photo in a layer above the app at its source anchor's
    /// exact on-screen frame. Call before dismissing the source surface.
    /// With Reduce Motion, no usable anchors, or no snapshots this records
    /// the handoff without any overlay so `land` simply reveals the tiles.
    /// Returns whether any copy was lifted, i.e. whether the caller should
    /// conceal its originals so the user never sees a photo twice.
    @discardableResult
    func stage(
        handoffID: UUID,
        sources: [AssistantTransitionFlightSource],
        motion: AssistantAttachmentFlightPlan.Motion = .momentum
    ) -> Bool {
        stage(
            handoffID: handoffID,
            entries: sources.map { ($0.attachmentID, $0.snapshot, $0.anchor, $0.cornerRadius) },
            motion: motion
        )
    }

    /// Single-photo staging whose attachment is bound later by
    /// `land(handoffID:on:)` (the composer camera).
    @discardableResult
    func stage(
        handoffID: UUID,
        snapshot: UIImage?,
        cornerRadius: CGFloat,
        source: AssistantTransitionAnchorKey = .scanSource,
        motion: AssistantAttachmentFlightPlan.Motion = .momentum
    ) -> Bool {
        stage(
            handoffID: handoffID,
            entries: snapshot.map { [(nil, $0, source, cornerRadius)] } ?? [],
            motion: motion
        )
    }

    /// Called by the composer once a single-photo handoff's attachment is
    /// staged. Binds an unbound camera copy to that tile.
    func land(handoffID: UUID, on attachmentID: UUID?) {
        guard phase == .staged(handoffID: handoffID) else { return }
        guard let attachmentID else {
            finish()
            return
        }
        for index in pieces.indices where pieces[index].attachmentID == nil {
            pieces[index].attachmentID = attachmentID
        }
        land(handoffID: handoffID, attachmentIDs: [attachmentID])
    }

    /// Called by the composer once the handoff's attachments are staged.
    /// Copies whose photo did not make it into the composer (duplicates,
    /// image limit) dissolve; the rest conceal their tiles and fly once the
    /// tiles' frames settle.
    func land(handoffID: UUID, attachmentIDs: [UUID]) {
        guard phase == .staged(handoffID: handoffID) else { return }
        stagingTimeoutTask?.cancel()
        let accepted = Set(attachmentIDs)
        var landing: [Piece] = []
        for piece in pieces {
            if let id = piece.attachmentID, accepted.contains(id) {
                landing.append(piece)
            } else {
                piece.layer.fadeOut()
            }
        }
        pieces = landing
        guard overlay != nil, !pieces.isEmpty else {
            finish()
            return
        }
        concealedAttachmentIDs = Set(pieces.compactMap(\.attachmentID))
        phase = .landing(handoffID: handoffID)
        landingTask = Task { [weak self] in
            await self?.awaitSettledTargets(handoffID: handoffID)
        }
    }

    /// Tab change, backgrounding, rotation, or a new handoff: drop the
    /// decoration and show the real tiles immediately.
    func cancel() {
        guard phase != .idle else { return }
        finish()
    }

    // MARK: Internals

    private func stage(
        handoffID: UUID,
        entries: [(attachmentID: UUID?, snapshot: UIImage, anchor: AssistantTransitionAnchorKey, cornerRadius: CGFloat)],
        motion: AssistantAttachmentFlightPlan.Motion
    ) -> Bool {
        finish()
        phase = .staged(handoffID: handoffID)
        self.motion = motion

        stagingTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.stagingTimeout)
            guard !Task.isCancelled else { return }
            self?.abandon(handoffID)
        }

        guard !reduceMotion(), !entries.isEmpty else { return false }

        var overlay: AssistantTransitionOverlay?
        var staged: [Piece] = []
        for entry in entries {
            guard let view = anchors[entry.anchor]?.view,
                  !view.isHidden,
                  let window = view.window,
                  let scene = window.windowScene
            else { continue }
            let layer = overlay ?? AssistantTransitionOverlay(scene: scene) { [weak self] in
                // Rotation or a window resize invalidates every measured
                // frame; reveal the real tiles instead of flying to stale ones.
                self?.cancel()
            }
            overlay = layer
            let frame = layer.convert(view.convert(view.bounds, to: window), from: window)
            guard AssistantAttachmentFlightPlan.isUsable(frame), layer.bounds.intersects(frame) else { continue }
            staged.append(Piece(
                attachmentID: entry.attachmentID,
                layer: layer.addPiece(snapshot: entry.snapshot, frame: frame, cornerRadius: entry.cornerRadius)
            ))
        }
        guard let overlay, !staged.isEmpty else {
            overlay?.tearDown()
            return false
        }
        self.overlay = overlay
        pieces = staged
        return true
    }

    private func awaitSettledTargets(handoffID: UUID) async {
        let ids = pieces.compactMap(\.attachmentID)
        let deadline = ContinuousClock.now.advanced(by: Self.landingTimeout)
        var previous: [UUID: CGRect] = [:]
        var stableReads: [UUID: Int] = [:]
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled, phase == .landing(handoffID: handoffID) else { return }
            for id in ids {
                let current = overlayFrame(for: .composerAttachment(id))
                stableReads[id] = AssistantAttachmentFlightPlan.isStable(previous[id], current)
                    ? (stableReads[id] ?? 0) + 1 : 0
                previous[id] = current
            }
            if ids.allSatisfy({ (stableReads[$0] ?? 0) >= 2 }) {
                fly(to: previous, handoffID: handoffID)
                return
            }
        }
        // Fly whatever settled in time; the rest simply appear.
        let settled = previous.filter { (stableReads[$0.key] ?? 0) >= 2 }
        guard !settled.isEmpty else {
            abandon(handoffID)
            return
        }
        fly(to: settled, handoffID: handoffID)
    }

    private func fly(to targets: [UUID: CGRect], handoffID: UUID) {
        guard let overlay else {
            finish()
            return
        }
        phase = .flying(handoffID: handoffID)
        let landingRadius = landingCornerRadius
        for piece in pieces {
            guard let attachmentID = piece.attachmentID, let target = targets[attachmentID] else {
                reveal(piece)
                continue
            }
            let plan = motion == .contract
                ? AssistantAttachmentFlightPlan.contraction(
                    source: piece.layer.frame,
                    target: target,
                    container: overlay.bounds,
                    reduceMotion: reduceMotion()
                )
                : AssistantAttachmentFlightPlan.momentum(
                    source: piece.layer.frame,
                    target: target,
                    container: overlay.bounds,
                    reduceMotion: reduceMotion()
                )
            guard plan.style == .flight else {
                reveal(piece)
                continue
            }
            let pieceID = piece.id
            piece.layer.fly(plan, targetCornerRadius: landingRadius) { [weak self] in
                self?.arrive(pieceID, handoffID: handoffID)
            }
        }
        if pieces.isEmpty {
            finish()
        }
    }

    /// The copy is exactly on its tile: reveal the real tile underneath
    /// before the copy dissolves, so there is never a frame without it.
    private func arrive(_ pieceID: UUID, handoffID: UUID) {
        guard phase == .flying(handoffID: handoffID),
              let index = pieces.firstIndex(where: { $0.id == pieceID })
        else { return }
        let piece = pieces.remove(at: index)
        if let attachmentID = piece.attachmentID {
            concealedAttachmentIDs.remove(attachmentID)
        }
        piece.layer.settle()
        if pieces.isEmpty {
            completeWithoutFade()
        }
    }

    /// No flight for this copy (off-screen tile, never settled): show the
    /// tile now and dissolve the copy where it is.
    private func reveal(_ piece: Piece) {
        pieces.removeAll { $0.id == piece.id }
        if let attachmentID = piece.attachmentID {
            concealedAttachmentIDs.remove(attachmentID)
        }
        piece.layer.fadeOut()
    }

    private func abandon(_ handoffID: UUID) {
        guard phase.handoffID == handoffID else { return }
        finish()
    }

    /// Every copy has landed and is dissolving on its own.
    private func completeWithoutFade() {
        stagingTimeoutTask?.cancel()
        stagingTimeoutTask = nil
        landingTask?.cancel()
        landingTask = nil
        concealedAttachmentIDs = []
        phase = .idle
        motion = .momentum
        overlay = nil
    }

    private func finish() {
        let remaining = pieces
        pieces = []
        completeWithoutFade()
        remaining.forEach { $0.layer.fadeOut() }
    }

    private func overlayFrame(for key: AssistantTransitionAnchorKey) -> CGRect? {
        guard let overlay,
              let view = anchors[key]?.view,
              let window = view.window,
              !view.isHidden
        else { return nil }
        return overlay.convert(view.convert(view.bounds, to: window), from: window)
    }
}

// MARK: - Overlay window

/// Never participates in hit testing, so the app stays fully interactive
/// while a photo is in flight. Reports size changes (rotation, Stage
/// Manager, split view) so stale geometry is abandoned.
private final class AssistantTransitionPassthroughWindow: UIWindow {
    var onResize: (() -> Void)?
    private var lastSize: CGSize = .zero

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        defer { lastSize = bounds.size }
        guard lastSize != .zero, bounds.size != lastSize else { return }
        onResize?()
    }
}

/// Hosts the layered copies for one handoff in a transient window. The
/// window hides itself once its last copy is gone.
@MainActor
private final class AssistantTransitionOverlay {
    private let window: AssistantTransitionPassthroughWindow
    private var liveCount = 0

    init(scene: UIWindowScene, onResize: @escaping () -> Void) {
        window = AssistantTransitionPassthroughWindow(windowScene: scene)
        // Above sheets in the app window, below system alerts.
        window.windowLevel = UIWindow.Level(UIWindow.Level.normal.rawValue + 10)
        window.backgroundColor = .clear
        window.isUserInteractionEnabled = false
        window.accessibilityElementsHidden = true
        window.isHidden = false
        window.onResize = onResize
    }

    var bounds: CGRect { window.bounds }

    func convert(_ rect: CGRect, from other: UIWindow) -> CGRect {
        window.convert(rect, from: other)
    }

    func addPiece(snapshot: UIImage, frame: CGRect, cornerRadius: CGFloat) -> AssistantTransitionPiece {
        liveCount += 1
        let piece = AssistantTransitionPiece(
            snapshot: snapshot,
            frame: frame,
            cornerRadius: cornerRadius,
            host: window.layer
        )
        // Each copy keeps its window alive until it has dissolved.
        piece.onRemoved = { [self] in
            liveCount -= 1
            if liveCount <= 0 { tearDown() }
        }
        return piece
    }

    func tearDown() {
        window.onResize = nil
        window.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        window.isHidden = true
    }
}

/// Core Animation layers for one travelling photo.
@MainActor
private final class AssistantTransitionPiece {
    /// Positions the copy; the image child clips to rounded corners.
    private let carrier = CALayer()
    private let imageLayer = CALayer()
    private var isRemoved = false
    var onRemoved: (() -> Void)?

    init(snapshot: UIImage, frame: CGRect, cornerRadius: CGFloat, host: CALayer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        carrier.frame = frame
        imageLayer.frame = carrier.bounds
        imageLayer.contents = snapshot.cgImage
        imageLayer.contentsGravity = .resizeAspectFill
        imageLayer.cornerRadius = cornerRadius
        imageLayer.cornerCurve = .continuous
        imageLayer.masksToBounds = true
        imageLayer.backgroundColor = UIColor(white: 0.11, alpha: 1).cgColor
        carrier.addSublayer(imageLayer)
        host.addSublayer(carrier)
        CATransaction.commit()
    }

    var frame: CGRect { carrier.frame }

    /// Every property shares the plan's explicit time samples, so the
    /// image's bounds, center and clipping radius stay perfectly in step.
    /// Linear interpolation between dense samples preserves the sampled
    /// velocity; a second easing curve would distort it.
    func fly(
        _ plan: AssistantAttachmentFlightPlan,
        targetCornerRadius: CGFloat,
        completion: @escaping @MainActor () -> Void
    ) {
        let samples = plan.keyframes(sourceRadius: imageLayer.cornerRadius, targetRadius: targetCornerRadius)
        let keyTimes = samples.keyTimes.map { NSNumber(value: $0) }
        let bounds = samples.frames.map { CGRect(origin: .zero, size: $0.size) }
        let endBounds = CGRect(origin: .zero, size: plan.target.size)

        func keyframes(_ path: String, values: [Any]) -> CAKeyframeAnimation {
            let animation = CAKeyframeAnimation(keyPath: path)
            animation.values = values
            animation.keyTimes = keyTimes
            animation.calculationMode = .linear
            animation.timingFunction = CAMediaTimingFunction(name: .linear)
            animation.duration = plan.duration
            return animation
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock {
            MainActor.assumeIsolated { completion() }
        }

        carrier.position = CGPoint(x: plan.target.midX, y: plan.target.midY)
        carrier.bounds = endBounds
        imageLayer.bounds = endBounds
        imageLayer.position = CGPoint(x: endBounds.midX, y: endBounds.midY)
        imageLayer.cornerRadius = targetCornerRadius

        carrier.add(keyframes("position", values: samples.frames.map {
            NSValue(cgPoint: CGPoint(x: $0.midX, y: $0.midY))
        }), forKey: "flight.position")
        carrier.add(keyframes("bounds", values: bounds.map { NSValue(cgRect: $0) }), forKey: "flight.bounds")
        imageLayer.add(keyframes("bounds", values: bounds.map { NSValue(cgRect: $0) }), forKey: "flight.imageBounds")
        imageLayer.add(keyframes("position", values: bounds.map {
            NSValue(cgPoint: CGPoint(x: $0.midX, y: $0.midY))
        }), forKey: "flight.imagePosition")
        imageLayer.add(keyframes("cornerRadius", values: samples.radii.map { NSNumber(value: Double($0)) }), forKey: "flight.radius")

        CATransaction.commit()
    }

    /// Landed: the real tile is already visible underneath, so the copy
    /// simply dissolves. No ring, pulse, or extra scale.
    func settle() {
        dissolve(duration: 0.1)
    }

    func fadeOut() {
        dissolve(duration: 0.18)
    }

    private func dissolve(duration: CFTimeInterval) {
        guard !isRemoved, carrier.animation(forKey: "dissolve") == nil else { return }
        CATransaction.begin()
        // Strong capture: the copy (and through it, its window) must outlive
        // the coordinator's reference until the dissolve has finished.
        CATransaction.setCompletionBlock { [self] in
            MainActor.assumeIsolated { remove() }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = carrier.presentation()?.opacity ?? carrier.opacity
        fade.toValue = 0
        fade.duration = duration
        carrier.opacity = 0
        carrier.add(fade, forKey: "dissolve")
        CATransaction.commit()
    }

    private func remove() {
        guard !isRemoved else { return }
        isRemoved = true
        carrier.removeFromSuperlayer()
        onRemoved?()
        onRemoved = nil
    }
}

// MARK: - Anchor

/// Invisible UIKit probe placed behind a SwiftUI view so the coordinator can
/// read its true on-screen frame (including sheet and tab container
/// transforms) on demand, rather than trusting a cached SwiftUI value.
struct AssistantTransitionAnchor: UIViewRepresentable {
    let key: AssistantTransitionAnchorKey
    let coordinator: AssistantAttachmentTransitionCoordinator

    func makeUIView(context: Context) -> AssistantTransitionAnchorView {
        let view = AssistantTransitionAnchorView()
        view.configure(key: key, coordinator: coordinator)
        return view
    }

    func updateUIView(_ uiView: AssistantTransitionAnchorView, context: Context) {
        uiView.configure(key: key, coordinator: coordinator)
    }
}

final class AssistantTransitionAnchorView: UIView {
    private var key: AssistantTransitionAnchorKey?
    private weak var coordinator: AssistantAttachmentTransitionCoordinator?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(key: AssistantTransitionAnchorKey, coordinator: AssistantAttachmentTransitionCoordinator) {
        if self.key != key || self.coordinator !== coordinator, let oldKey = self.key {
            self.coordinator?.unregister(self, for: oldKey)
        }
        self.key = key
        self.coordinator = coordinator
        if window != nil {
            coordinator.register(self, for: key)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let key, let coordinator else { return }
        if window != nil {
            coordinator.register(self, for: key)
        } else {
            coordinator.unregister(self, for: key)
        }
    }
}
