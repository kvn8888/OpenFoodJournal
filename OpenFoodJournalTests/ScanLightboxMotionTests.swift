// OpenFoodJournal — Lightbox scan review motion and rules
// AGPL-3.0 License
//
// Deterministic, UI-free checks for the Lightbox review: the capture flight
// (viewfinder → hero, no overshoot), the momentum landing used by
// Ask Assistant (continuous position and velocity through the spring
// hand-off, rebound from momentum, subpixel settle), camera reveal geometry,
// review rules, the handoff encoder's per-photo snapshots, and the
// transition coordinator's multi-photo fallbacks. Fixture images only.

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct ScanLightboxMotionTests {
    /// The reference phone (440 pt wide): hero card → 3:4 composer tile.
    nonisolated private static let hero = CGRect(x: 16, y: 120, width: 408, height: 522)
    nonisolated private static let tile = CGRect(x: 29, y: 640, width: 102, height: 136)
    /// The same drop the HTML reference was measured on (≈295 pt).
    nonisolated private static let referenceDrop: Double = 295

    // MARK: Spring

    @Test("the analytic spring starts at its state and its velocity is the derivative of its position")
    func springIsSelfConsistent() {
        let springs = [
            DampedSpring(response: 0.175, dampingRatio: 1),
            DampedSpring(response: 0.40, dampingRatio: 0.77),
            DampedSpring(response: 0.30, dampingRatio: 1.4),
        ]
        let start = DampedSpring.State(position: 0.35, velocity: 7)
        for spring in springs {
            let zero = spring.state(from: start, after: 0)
            #expect(abs(zero.position - start.position) < 1e-12)
            #expect(abs(zero.velocity - start.velocity) < 1e-9)
            for time in stride(from: 0.01, through: 0.9, by: 0.05) {
                let h = 1e-6
                let numeric = (spring.state(from: start, after: time + h).position
                    - spring.state(from: start, after: time - h).position) / (2 * h)
                #expect(abs(numeric - spring.state(from: start, after: time).velocity) < 1e-4)
            }
            let late = spring.state(from: start, after: 3)
            #expect(abs(late.position - 1) < 1e-4)
            #expect(abs(late.velocity) < 1e-3)
        }
    }

    // MARK: Momentum landing

    @Test("hand-off at 25% of the reference keeps the measured position and tangent")
    func handoffMatchesReference() {
        typealias L = AssistantMomentumLanding
        #expect(abs(L.handoffTime - 0.125) < 1e-12)
        #expect(L.handoffState.x.position == 0.8037)
        #expect(L.handoffState.y.position == 0.3542)
        #expect(abs(L.handoffState.x.velocity - 6.2436) < 0.001)
        #expect(abs(L.handoffState.y.velocity - 7.1346) < 0.001)
        #expect(L.horizontalSpring == DampedSpring(response: 0.175, dampingRatio: 1))
        #expect(L.verticalSpring == DampedSpring(response: 0.40, dampingRatio: 0.77))

        // Before the hand-off the photo is exactly on the measured send path.
        for time in stride(from: 0.0, to: L.handoffTime, by: 0.01) {
            let sample = L.sample(at: time)
            let path = AssistantSendPath.progress(at: time / L.referenceDuration)
            #expect(sample.x.position == path.x)
            #expect(sample.y.position == path.y)
        }
    }

    @Test("position and velocity are continuous through the spring hand-off on both axes")
    func continuityThroughHandoff() {
        typealias L = AssistantMomentumLanding
        let epsilon = 1e-7
        let before = L.sample(at: L.handoffTime - epsilon)
        let after = L.sample(at: L.handoffTime + epsilon)
        #expect(abs(before.x.position - after.x.position) < 1e-5)
        #expect(abs(before.y.position - after.y.position) < 1e-5)
        #expect(abs(before.x.velocity - after.x.velocity) < 1e-3)
        #expect(abs(before.y.velocity - after.y.velocity) < 1e-3)
        #expect(abs(before.size - after.size) < 1e-5)

        // No discontinuity anywhere in rendered frames either: consecutive
        // 120 Hz frames never jump more than the motion's peak speed allows.
        let duration = L.duration(from: Self.hero, to: Self.tile)
        let times = L.keyTimes(duration: duration)
        let frames = times.map { L.frame(from: Self.hero, to: Self.tile, at: $0, duration: duration) }
        for (a, b) in zip(frames, frames.dropFirst()) {
            #expect(abs(b.midX - a.midX) < 40)
            #expect(abs(b.midY - a.midY) < 40)
        }
    }

    @Test("the vertical rebound comes from momentum: it crosses the tile moving fast, never stalls on it")
    func reboundFromMomentum() {
        typealias L = AssistantMomentumLanding
        var crossing: (time: Double, velocity: Double)?
        var peak = 0.0
        var previous = L.sample(at: 0)
        for step in 1...14_000 {
            let time = Double(step) / 10_000
            let sample = L.sample(at: time)
            if crossing == nil, previous.y.position < 1, sample.y.position >= 1 {
                crossing = (time, sample.y.velocity)
            }
            if crossing == nil, time >= L.handoffTime {
                // Approaching under the spring: the photo keeps moving toward
                // the tile; it never decelerates to rest before overshooting.
                #expect(sample.y.velocity > 0.5)
            }
            peak = max(peak, sample.y.position)
            // The fast horizontal channel is critically damped: no sideways
            // overshoot, and the photo's size never grows past the tile.
            #expect(sample.x.position <= 1 + 1e-9)
            #expect(sample.size <= 1)
            previous = sample
        }
        #expect(crossing != nil)
        if let cross = crossing {
            #expect(abs(cross.time - 0.292) < 0.005)
            // ≈254 pt/s at the reference drop.
            #expect(abs(cross.velocity * Self.referenceDrop - 254) < 4)
        }
        // ≈7 pt past the tile at the reference drop, then back.
        #expect(abs((peak - 1) * Self.referenceDrop - 7) < 0.3)
    }

    @Test("the landing settles to subpixel, low-velocity rest in about 630 ms and ends exactly on target")
    func settles() {
        typealias L = AssistantMomentumLanding
        let referenceSource = CGRect(x: 70, y: 100, width: 300, height: 300)
        let referenceTarget = referenceSource.offsetBy(dx: 0, dy: Self.referenceDrop)
        let duration = L.duration(from: referenceSource, to: referenceTarget)
        #expect(abs(duration - 0.631) < 0.01)

        let heroDuration = L.duration(from: Self.hero, to: Self.tile)
        #expect(heroDuration > 0.6 && heroDuration < 0.67)
        let rest = L.sample(at: heroDuration)
        let spanX = Double(max(abs(Self.tile.midX - Self.hero.midX), abs(Self.tile.width - Self.hero.width), abs(Self.tile.height - Self.hero.height)))
        let spanY = Double(abs(Self.tile.midY - Self.hero.midY))
        #expect(abs(1 - rest.x.position) * spanX < L.positionTolerance)
        #expect(abs(1 - rest.y.position) * spanY < L.positionTolerance)
        #expect(abs(rest.x.velocity) * spanX < L.velocityTolerance)
        #expect(abs(rest.y.velocity) * spanY < L.velocityTolerance)

        #expect(L.frame(from: Self.hero, to: Self.tile, at: 0, duration: heroDuration) == Self.hero)
        #expect(L.frame(from: Self.hero, to: Self.tile, at: heroDuration, duration: heroDuration) == Self.tile)
        #expect(L.cornerRadius(from: 34, to: 15, at: heroDuration, duration: heroDuration) == 15)
        // Radius and crop follow the clamped leading channel: never past 15.
        for time in L.keyTimes(duration: heroDuration) {
            let radius = L.cornerRadius(from: 34, to: 15, at: time, duration: heroDuration)
            #expect(radius >= 15 - 1e-9 && radius <= 34 + 1e-9)
            let frame = L.frame(from: Self.hero, to: Self.tile, at: time, duration: heroDuration)
            #expect(frame.width >= Self.tile.width - 1e-6 && frame.width <= Self.hero.width + 1e-6)
        }
        #expect(L.duration(from: Self.hero, to: Self.hero) <= L.maximumDuration)
    }

    // MARK: Capture flight

    @Test("capture flight: viewfinder to hero on the measured path, with no end overshoot")
    func captureFlightHasNoOvershoot() {
        typealias C = ScanLightboxCaptureMotion
        let viewfinder = CGRect(x: 0, y: -8, width: 402, height: 860)
        // Slightly right of center so both center axes actually travel.
        let hero = CGRect(x: 18, y: 74, width: 370, height: 478)
        #expect(C.frame(from: viewfinder, to: hero, progress: 0) == viewfinder)
        #expect(C.frame(from: viewfinder, to: hero, progress: 1) == hero)
        #expect(C.cornerRadius(from: 0, to: 34, progress: 0) == 0)
        #expect(C.cornerRadius(from: 0, to: 34, progress: 1) == 34)

        var previous = viewfinder
        var previousRadius: CGFloat = 0
        for step in 1...200 {
            let progress = Double(step) / 200
            let frame = C.frame(from: viewfinder, to: hero, progress: progress)
            let radius = C.cornerRadius(from: 0, to: 34, progress: progress)
            // Center and size move monotonically toward the hero and never
            // pass it: no overshoot, no pulse, no bounce at the end. (Edges
            // may cross while Y lags X; that is the measured path.)
            #expect(frame.midX >= previous.midX - 1e-9 && frame.midX <= hero.midX + 1e-9)
            #expect(frame.midY <= previous.midY + 1e-9 && frame.midY >= hero.midY - 1e-9)
            #expect(frame.width <= previous.width + 1e-9 && frame.width >= hero.width - 1e-9)
            #expect(frame.height <= previous.height + 1e-9 && frame.height >= hero.height - 1e-9)
            #expect(radius >= previousRadius - 1e-9 && radius <= 34 + 1e-9)
            previous = frame
            previousRadius = radius
        }
        #expect(abs(C.duration - 0.448) < 1e-9)
    }

    // MARK: Camera reveal

    @Test("Add Angle and Retake open the camera from their control and fold back into it")
    func cameraRevealGeometry() {
        typealias R = ScanLightboxCameraReveal
        let viewfinder = CGRect(x: 0, y: -10, width: 402, height: 860)
        let tile = CGRect(x: 160, y: 600, width: 72, height: 60)
        let closed = R.hole(origin: tile, originRadius: 14, viewfinder: viewfinder, progress: 0)
        #expect(closed.rect == tile)
        #expect(closed.radius == 14)
        let open = R.hole(origin: tile, originRadius: 14, viewfinder: viewfinder, progress: 1)
        #expect(open.rect.contains(viewfinder))
        #expect(open.radius == 0)
        let missing = R.hole(origin: .zero, originRadius: 14, viewfinder: viewfinder, progress: 0)
        #expect(missing.rect.width == 0 && missing.rect.midX == viewfinder.midX)
        #expect(R.controlsOpacity(progress: 0) == 0)
        #expect(R.controlsOpacity(progress: R.controlsFadeEnd) == 1)
        #expect(R.controlsOpacity(progress: 1) == 1)
    }

    @Test("camera reveal translates the named frames into mask-local space and covers the review safe area")
    func cameraRevealCoversSafeArea() {
        typealias R = ScanLightboxCameraReveal
        let bounds = CGRect(x: 0, y: 0, width: 390, height: 750)
        let reviewFrame = CGRect(x: 20, y: 44, width: 390, height: 750)
        // The measured preview ends at the content edge, leaving a 34 pt
        // bottom safe area (and leading/top/trailing insets) to be covered.
        let staleViewfinder = CGRect(x: 20, y: 44, width: 390, height: 750)
        let safeArea = EdgeInsets(top: 24, leading: 20, bottom: 34, trailing: 10)
        let origin = CGRect(x: 110, y: 644, width: 72, height: 60)
        let coverage = R.coverage(
            viewfinder: staleViewfinder, reviewFrame: reviewFrame,
            bounds: bounds, safeArea: safeArea
        )
        #expect(coverage == CGRect(x: -20, y: -24, width: 420, height: 808))
        #expect(R.localFrame(origin, reviewFrame: reviewFrame, bounds: bounds)
                == CGRect(x: 90, y: 600, width: 72, height: 60))
        // Use the union when the camera extends beyond the review safe area.
        let wider = CGRect(x: -10, y: 15, width: 450, height: 870)
        #expect(R.coverage(viewfinder: wider, reviewFrame: reviewFrame,
                           bounds: bounds, safeArea: safeArea)
                == CGRect(x: -30, y: -29, width: 450, height: 870))
        #expect(R.coverage(viewfinder: .zero, reviewFrame: reviewFrame,
                           bounds: bounds, safeArea: safeArea) == coverage)

        var mask = ScanLightboxCameraRevealMask(
            progress: 0, origin: origin, originRadius: 14,
            viewfinder: staleViewfinder, reviewFrame: reviewFrame, safeArea: safeArea
        )
        let bottomSafeArea = CGPoint(x: 195, y: 782)
        #expect(mask.path(in: bounds).contains(bottomSafeArea, eoFill: true))
        mask.progress = 0.001
        #expect(!mask.path(in: bounds).contains(CGPoint(x: 126, y: 630), eoFill: true))
        #expect(mask.path(in: bounds).contains(bottomSafeArea, eoFill: true))
        mask.progress = 0.999
        #expect(!mask.path(in: bounds).contains(bottomSafeArea, eoFill: true))
        mask.progress = 1
        #expect(mask.path(in: bounds).isEmpty)
        // Closing restores the same fully opaque review at the endpoint.
        mask.progress = 0
        #expect(mask.path(in: bounds).contains(bottomSafeArea, eoFill: true))
    }

    @Test("settled camera reveal never paints review pixels, even with missing preview geometry")
    func cameraRevealEmptyEndpoint() {
        let bounds = CGRect(x: 0, y: 0, width: 744, height: 960)
        let mask = ScanLightboxCameraRevealMask(
            progress: 1, origin: .zero, originRadius: 14,
            viewfinder: .zero, reviewFrame: .zero,
            safeArea: EdgeInsets(top: 24, leading: 0, bottom: 34, trailing: 0)
        )
        #expect(mask.path(in: bounds).isEmpty)
    }

    // MARK: Rules

    @Test("review copy, limits, and chips follow the Lightbox design")
    func reviewRules() {
        typealias R = ScanLightboxRules
        #expect(ScanLightboxMetrics.maximumPhotos == ScanService.maxImagesPerScan)
        #expect(ScanLightboxMetrics.maximumPhotos == AssistantPhotoHandoff.maximumImages)
        #expect(ScanLightboxMetrics.maximumPhotos == 10)
        #expect(ScanService.maxImagesPerCalculatorOCR == 4)
        #expect(R.countLabel(count: 1) == "1 of 10")
        #expect(R.countLabel(count: 9) == "9 of 10")
        #expect(R.countLabel(count: 10) == "10 of 10 · limit")
        #expect(R.retakeTitle(count: 1) == "Retake")
        #expect(R.retakeTitle(count: 2) == "Start over")
        #expect(!R.canRemove(count: 1))
        #expect(R.canRemove(count: 2))
        #expect((0..<10).allSatisfy { R.canAddPhoto(count: $0) })
        #expect(!R.canAddPhoto(count: 10))
        #expect(!R.canAddPhoto(count: 11))
        #expect(R.cameraChip(intent: .addAngle, count: 9, mode: .foodPhoto).text == "Angle 10 of 10")
        #expect(R.stripTitle(mode: .foodPhoto) == "Angles")
        #expect(R.stripTitle(mode: .label) == "Photos")
        let addFood = R.cameraChip(intent: .addAngle, count: 1, mode: .foodPhoto)
        #expect(addFood.text == "Angle 2 of 10" && !addFood.isWarning)
        let addLabel = R.cameraChip(intent: .addAngle, count: 2, mode: .label)
        #expect(addLabel.text == "Photo 3 of 10" && !addLabel.isWarning)
        let retakeOne = R.cameraChip(intent: .retake, count: 1, mode: .foodPhoto)
        #expect(retakeOne.text == "Retake photo" && !retakeOne.isWarning)
        let startOver = R.cameraChip(intent: .retake, count: 3, mode: .foodPhoto)
        #expect(startOver.text == "Replaces all 3 photos" && startOver.isWarning)
    }

    @Test("remove selects the neighbor; undo restores in place only while there is room")
    func removeAndUndo() {
        typealias R = ScanLightboxRules
        #expect(R.selectionAfterRemoving(index: 1, remainingCount: 3) == 1)
        #expect(R.selectionAfterRemoving(index: 3, remainingCount: 3) == 2)
        #expect(R.selectionAfterRemoving(index: 0, remainingCount: 0) == nil)
        #expect(R.restoreIndex(originalIndex: 1, currentCount: 2) == 1)
        #expect(R.restoreIndex(originalIndex: 3, currentCount: 2) == 2)
        #expect(R.restoreIndex(originalIndex: 0, currentCount: 9) == 0)
        #expect(R.restoreIndex(originalIndex: 0, currentCount: 10) == nil)
    }

    @Test("the sheet swipe-down only dismisses when no flight, handoff, or camera owns the photos")
    func dismissalGate() {
        typealias R = ScanLightboxRules
        #expect(R.allowsInteractiveDismiss(isCaptureFlightActive: false, isPreparingHandoff: false, isCameraOpenOverPhotos: false))
        #expect(!R.allowsInteractiveDismiss(isCaptureFlightActive: true, isPreparingHandoff: false, isCameraOpenOverPhotos: false))
        #expect(!R.allowsInteractiveDismiss(isCaptureFlightActive: false, isPreparingHandoff: true, isCameraOpenOverPhotos: false))
        #expect(!R.allowsInteractiveDismiss(isCaptureFlightActive: false, isPreparingHandoff: false, isCameraOpenOverPhotos: true))
    }

    @Test("hero card fills the width up to 1.36× tall and shrinks with its stage")
    func cardSizing() {
        #expect(ScanLightboxMetrics.cardSize(in: CGSize(width: 408, height: 900)) == CGSize(width: 408, height: 408 * 1.36))
        #expect(ScanLightboxMetrics.cardSize(in: CGSize(width: 408, height: 300)) == CGSize(width: 408, height: 300))
        #expect(ScanLightboxMetrics.cardSize(in: .zero) == .zero)
    }

    @Test("the demo camera's still is exactly its aspect-filled viewfinder crop")
    func demoCrop() {
        let crop = ScanLightboxRules.aspectFillCrop(
            imageSize: CGSize(width: 900, height: 1200),
            viewportSize: CGSize(width: 402, height: 874)
        )
        #expect(crop.height == 1200)
        #expect(abs(crop.width / crop.height - 402.0 / 874.0) < 0.002)
        #expect(abs(crop.midX - 450) <= 0.5)
        let wide = ScanLightboxRules.aspectFillCrop(
            imageSize: CGSize(width: 1200, height: 900),
            viewportSize: CGSize(width: 900, height: 300)
        )
        #expect(wide.width == 1200 && wide.height == 400)
    }

    @Test("the Lightbox demo requires UI-test mode and parses its launch options")
    func demoResolution() {
        typealias D = ScanLightboxDemo
        #expect(D.resolve(arguments: ["app", "-ofj-scan-review-demo"], environment: [:]) == nil)
        #expect(D.resolve(arguments: ["app", "-ofj-scan-review-demo"], environment: ["OFJ_UI_TEST_MODE": "1"]) == .interactive)
        #expect(D.resolve(arguments: ["app", "-ofj-scan-review-demo", "autoplay"], environment: ["OFJ_UI_TEST_MODE": "1"]) == .autoplay)
        #expect(D.resolve(arguments: ["app"], environment: ["OFJ_UI_TEST_MODE": "1", "OFJ_SCAN_REVIEW_DEMO": "1"]) == .interactive)
        #expect(D.resolve(arguments: ["app"], environment: ["OFJ_UI_TEST_MODE": "1"]) == nil)
    }

    // MARK: Handoff staging

    @Test("every photo gets an upright snapshot; the lead is drawn at its hero resolution")
    func encoderSnapshots() async throws {
        let first = AssistantScanHandoffFixture.image(seed: 0, size: CGSize(width: 1400, height: 3000))
        let second = AssistantScanHandoffFixture.image(seed: 1, size: CGSize(width: 900, height: 1200))
        let leadDimension = AssistantPhotoHandoffEncoder.leadSnapshotDimension(
            imageSize: first.size,
            displaySize: CGSize(width: 408, height: 522),
            displayScale: 3
        )
        // Aspect-fill by width: 408 pt × 3 = 1224 px wide → 2623 px tall,
        // capped by the image (3000) and the memory ceiling (2600).
        #expect(leadDimension == AssistantPhotoHandoffEncoder.maximumLeadSnapshotDimension)
        #expect(AssistantPhotoHandoffEncoder.leadSnapshotDimension(
            imageSize: CGSize(width: 300, height: 400),
            displaySize: CGSize(width: 408, height: 522),
            displayScale: 3
        ) == 400)
        #expect(AssistantPhotoHandoffEncoder.leadSnapshotDimension(
            imageSize: first.size,
            displaySize: .zero,
            displayScale: 3
        ) == AssistantPhotoHandoffEncoder.snapshotDimension)

        let payload = await AssistantPhotoHandoffEncoder.prepare(
            images: [first, second],
            leadIndex: 0,
            leadSnapshotDimension: 1600
        )
        #expect(payload.attachments.count == 2)
        #expect(payload.leadAttachmentID == payload.attachments[0].id)
        #expect(Set(payload.transitionSnapshots.keys) == Set(payload.attachments.map(\.id)))
        let lead = try #require(payload.transitionSnapshot?.cgImage)
        #expect(max(lead.width, lead.height) == 1600)
        let secondary = try #require(payload.transitionSnapshots[payload.attachments[1].id]?.cgImage)
        #expect(max(secondary.width, secondary.height) <= Int(AssistantPhotoHandoffEncoder.secondarySnapshotDimension))
        // Uploads are unchanged by the larger lead snapshot.
        let upload = try #require(UIImage(data: payload.attachments[0].data)?.cgImage)
        #expect(max(upload.width, upload.height) == Int(AssistantPhotoHandoffEncoder.maxUploadDimension))
    }

    @Test("multi-photo staging without anchors lifts nothing and lands as a plain reveal")
    func coordinatorMultiPhotoFallback() {
        let coordinator = AssistantAttachmentTransitionCoordinator()
        coordinator.reduceMotion = { false }
        let handoffID = UUID()
        let ids = [UUID(), UUID(), UUID()]
        let sources = ids.enumerated().map { index, id in
            AssistantTransitionFlightSource(
                attachmentID: id,
                snapshot: AssistantScanHandoffFixture.image(seed: index),
                anchor: index == 0 ? .scanSource : .scanPhoto(UUID()),
                cornerRadius: index == 0 ? 34 : 14
            )
        }
        // No registered anchors (no window): nothing can be lifted, so the
        // scan screen must not conceal its originals.
        #expect(coordinator.stage(handoffID: handoffID, sources: sources) == false)
        #expect(coordinator.phase == .staged(handoffID: handoffID))

        coordinator.land(handoffID: UUID(), attachmentIDs: ids)
        #expect(coordinator.phase == .staged(handoffID: handoffID), "a different handoff must not consume this stage")

        coordinator.land(handoffID: handoffID, attachmentIDs: ids)
        #expect(coordinator.phase == .idle)
        #expect(coordinator.concealedAttachmentIDs.isEmpty)
        #expect(ids.allSatisfy { !coordinator.conceals($0) })
    }

    @Test("Reduce Motion stages no copies for a Lightbox handoff")
    func coordinatorReduceMotion() {
        let coordinator = AssistantAttachmentTransitionCoordinator()
        coordinator.reduceMotion = { true }
        let id = UUID()
        let lifted = coordinator.stage(
            handoffID: UUID(),
            sources: [AssistantTransitionFlightSource(
                attachmentID: id,
                snapshot: AssistantScanHandoffFixture.image(seed: 0),
                anchor: .scanSource,
                cornerRadius: 34
            )]
        )
        #expect(!lifted)
        coordinator.cancel()
        #expect(coordinator.phase == .idle)
        #expect(!coordinator.conceals(id))
    }
}
