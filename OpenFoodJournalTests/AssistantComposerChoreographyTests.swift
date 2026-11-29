// OpenFoodJournal — Assistant motion composer choreography tests
// AGPL-3.0 License

import Foundation
import SwiftUI
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct AssistantComposerChoreographyTests {
    // MARK: Feature gate

    @Test("motion composer ships to Debug and Preview, not Release")
    func featureGate() {
        #expect(AssistantComposerMotionFeature.isEnabled(in: .debug))
        #expect(AssistantComposerMotionFeature.isEnabled(in: .preview))
        #expect(!AssistantComposerMotionFeature.isEnabled(in: .release))
    }

    // MARK: Send path

    @Test("send path: X leads Y at the first quarter and both are nearly done halfway")
    func sendPathShape() {
        let quarter = AssistantSendPath.progress(at: 0.25)
        #expect(abs(quarter.x - 0.80) < 0.01)
        #expect(abs(quarter.y - 0.35) < 0.01)
        let half = AssistantSendPath.progress(at: 0.5)
        #expect(abs(half.x - 0.99) < 0.01)
        #expect(abs(half.y - 0.87) < 0.01)
        #expect(AssistantSendPath.duration == 0.5)

        // Endpoints, clamping, and non-finite input.
        for (time, expected) in [(0.0, 0.0), (1.0, 1.0), (-3.0, 0.0), (7.0, 1.0), (Double.nan, 1.0)] {
            let point = AssistantSendPath.progress(at: time)
            #expect(point.x == expected)
            #expect(point.y == expected)
        }
    }

    @Test("send path progress is monotonic on both axes")
    func sendPathMonotonic() {
        var previous = AssistantSendPath.progress(at: 0)
        for step in 1...200 {
            let current = AssistantSendPath.progress(at: Double(step) / 200)
            #expect(current.x >= previous.x - 1e-9)
            #expect(current.y >= previous.y - 1e-9)
            previous = current
        }
    }

    @Test("send frames start at the draft frame and land exactly on the destination")
    func sendFrames() {
        let tile = CGRect(x: 20, y: 600, width: 102, height: 136)
        let sent = CGRect(x: 250, y: 200, width: 120, height: 160)
        #expect(AssistantSendPath.frame(from: tile, to: sent, at: 0, scalesToTarget: true) == tile)
        #expect(AssistantSendPath.frame(from: tile, to: sent, at: 1, scalesToTarget: true) == sent)

        // Rightward displacement leads upward displacement.
        let early = AssistantSendPath.frame(from: tile, to: sent, at: 0.25, scalesToTarget: true)
        let xShare = (early.midX - tile.midX) / (sent.midX - tile.midX)
        let yShare = (early.midY - tile.midY) / (sent.midY - tile.midY)
        #expect(xShare > yShare + 0.3)

        // Text keeps its (destination-wrapped) size the whole way.
        let text = CGRect(x: 30, y: 700, width: 180, height: 22)
        let label = CGRect(x: 190, y: 260, width: 180, height: 22)
        let mid = AssistantSendPath.frame(from: text, to: label, at: 0.4, scalesToTarget: false)
        #expect(mid.size == text.size)

        #expect(AssistantSendPath.cornerRadius(from: 15, to: 14, at: 1) == 14)
        #expect(AssistantSendPath.bubbleFillOpacity(at: 0.5) == 0)
        #expect(AssistantSendPath.bubbleFillOpacity(at: 1) == 1)
    }

    @Test("flight readiness needs every destination, then stability or a grace period")
    func flightReadiness() {
        let a = AssistantSendFlightCoordinator.DestinationKey.attachment(UUID())
        let t = AssistantSendFlightCoordinator.DestinationKey.text(messageID: UUID())
        let frame = CGRect(x: 10, y: 10, width: 100, height: 100)
        #expect(!AssistantSendFlightCoordinator.readiness(keys: [], current: [:], previous: [:], waitedLongEnough: true))
        #expect(!AssistantSendFlightCoordinator.readiness(keys: [a, t], current: [a: frame], previous: [a: frame], waitedLongEnough: true))
        #expect(!AssistantSendFlightCoordinator.readiness(keys: [a], current: [a: frame], previous: [:], waitedLongEnough: false))
        #expect(AssistantSendFlightCoordinator.readiness(keys: [a], current: [a: frame], previous: [a: frame], waitedLongEnough: false))
        #expect(AssistantSendFlightCoordinator.readiness(keys: [a], current: [a: frame], previous: [:], waitedLongEnough: true))
        #expect(!AssistantSendFlightCoordinator.readiness(keys: [a], current: [a: .zero], previous: [a: .zero], waitedLongEnough: true))
    }

    @Test("a flight conceals only its destinations, honours Reduce Motion, and cancels cleanly")
    func flightCoordinatorLifecycle() {
        let coordinator = AssistantSendFlightCoordinator()
        coordinator.reduceMotion = { false }
        let messageID = UUID()
        let photoID = UUID()
        let image = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        coordinator.begin(messageID: messageID, items: [
            .init(id: .attachment(photoID), source: CGRect(x: 0, y: 0, width: 102, height: 136),
                  content: .image(image, sourceRadius: 15, targetRadius: 14)),
            .init(id: .text(messageID: messageID), source: CGRect(x: 0, y: 0, width: 200, height: 22),
                  content: .text("Hello")),
        ])
        #expect(coordinator.tracks(messageID: messageID))
        #expect(coordinator.isConcealed(.attachment(photoID)))
        #expect(coordinator.isConcealed(.text(messageID: messageID)))
        #expect(!coordinator.isConcealed(.attachment(UUID())))
        #expect(!coordinator.showsBubbleFill(messageID: messageID))

        // Frames for unrelated destinations are ignored.
        coordinator.report(.attachment(UUID()), frame: CGRect(x: 1, y: 1, width: 10, height: 10))
        #expect(coordinator.destinations.count == 0)
        coordinator.report(.attachment(photoID), frame: CGRect(x: 1, y: 1, width: 10, height: 10))
        #expect(coordinator.destinations.count == 1)

        coordinator.cancel()
        #expect(coordinator.flight == nil)
        #expect(!coordinator.isConcealed(.attachment(photoID)))
        #expect(coordinator.showsBubbleFill(messageID: messageID))

        // Reduce Motion: the message simply appears.
        coordinator.reduceMotion = { true }
        coordinator.begin(messageID: messageID, items: [
            .init(id: .text(messageID: messageID), source: CGRect(x: 0, y: 0, width: 200, height: 22),
                  content: .text("Hello")),
        ])
        #expect(coordinator.flight == nil)

        // Degenerate sources never start a flight.
        coordinator.reduceMotion = { false }
        coordinator.begin(messageID: messageID, items: [
            .init(id: .text(messageID: messageID), source: .zero, content: .text("Hello")),
        ])
        #expect(coordinator.flight == nil)
    }

    @Test("resending an edited photo and caption starts a flight to an existing stationary row")
    func stationaryEditDestinations() async throws {
        let coordinator = AssistantSendFlightCoordinator()
        coordinator.reduceMotion = { false }
        let messageID = UUID()
        let photo = AssistantSendFlightCoordinator.DestinationKey.attachment(UUID())
        let caption = AssistantSendFlightCoordinator.DestinationKey.text(messageID: messageID)
        let transcript = VStack {
            Color.blue.frame(width: 100, height: 100)
                .assistantSendDestination(photo, coordinator: coordinator)
            Text("Edited caption")
                .assistantSendDestination(caption, coordinator: coordinator)
        }
        .coordinateSpace(name: AssistantComposerStage.coordinateSpace)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: transcript)
        window.isHidden = false
        defer {
            window.isHidden = true
            coordinator.cancel()
        }
        window.layoutIfNeeded()
        // Let the existing row finish its initial layout before sending again.
        try await Task.sleep(for: .milliseconds(80))
        let source = CGRect(x: 20, y: 550, width: 80, height: 90)
        coordinator.begin(messageID: messageID, items: [
            .init(id: photo, source: source, content: .image(UIImage(), sourceRadius: 15, targetRadius: 14)),
            .init(id: caption, source: source, content: .text("Edited caption")),
        ])
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while coordinator.flight != nil, coordinator.flight?.startedAt == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(coordinator.flight?.startedAt != nil)
        #expect(coordinator.destinations[photo] != nil)
        #expect(coordinator.destinations[caption] != nil)
    }

    // MARK: `+` → panel morph

    @Test("the + surface starts on the control, ends on the panel, and reveals nearest rows first")
    func attachmentMorphGeometry() {
        let add = CGRect(x: 19, y: 700, width: 38, height: 38)
        let geometry = AssistantAttachmentMorphGeometry(addButton: add, contentSize: CGSize(width: 248, height: 182))
        #expect(geometry.rect(at: 0) == add)
        #expect(geometry.to.maxY == add.maxY + 8)
        #expect(geometry.to.minX == add.minX - 8)
        #expect(geometry.rect(at: 1) == geometry.to)
        #expect(geometry.cornerRadius(at: 0) == 19)
        #expect(geometry.cornerRadius(at: 1) == AssistantMotionComposerMetrics.panelRadius)

        // Overshoot never shrinks the surface below the control.
        let undershoot = geometry.rect(at: -0.1)
        #expect(undershoot.width >= add.width && undershoot.height >= add.height)

        // The panel has no glass at the bare trigger, including spring undershoot.
        #expect(AssistantMorphCurve.menuGlassOpacity(at: -0.1) == 0)
        #expect(AssistantMorphCurve.menuGlassOpacity(at: 0) == 0)
        #expect(AssistantMorphCurve.menuGlassOpacity(at: 0.25) == 0.5)
        #expect(AssistantMorphCurve.menuGlassOpacity(at: 1.1) == 1)

        // The glyph is pinned at the control and gone by a third of the way.
        let center = geometry.glyphCenter(at: 0.5)
        let rect = geometry.rect(at: 0.5)
        #expect(abs(center.x + rect.minX - add.midX) < 0.001)
        #expect(geometry.glyphOpacity(at: 0) == 1)
        #expect(geometry.glyphOpacity(at: 0.35) == 0)
        #expect(geometry.glyphRotationDegrees(at: 1) == 45)

        // Bottom row (index 2, nearest the +) leads the top row.
        #expect(geometry.rowOpacity(index: 2, count: 3, at: 0.5) > geometry.rowOpacity(index: 0, count: 3, at: 0.5))
        #expect(geometry.rowOpacity(index: 0, count: 3, at: 1) == 1)

        #expect(!AssistantAttachmentMorphGeometry.isInteractive(target: 1, progress: 0.4))
        #expect(AssistantAttachmentMorphGeometry.isInteractive(target: 1, progress: 0.8))
        #expect(!AssistantAttachmentMorphGeometry.isInteractive(target: 0, progress: 0.9))

        // The panel stays on screen near the trailing edge.
        let clamped = AssistantAttachmentMorphGeometry(
            addButton: CGRect(x: 300, y: 700, width: 38, height: 38),
            contentSize: CGSize(width: 248, height: 182),
            horizontalLimit: 394
        )
        #expect(clamped.to.maxX <= 394)
    }

    @Test("attachment options honour the image limit and camera availability")
    func attachmentOptions() {
        let full = AssistantAttachmentMenuOption.options(remainingImageSlots: 0, cameraAvailable: true, isSample: false)
        #expect(full.map(\.action) == [.camera, .library, .pdf])
        #expect(!full[0].isEnabled && !full[1].isEnabled && full[2].isEnabled)
        #expect(full[0].subtitle == "Image limit reached")

        let noCamera = AssistantAttachmentMenuOption.options(remainingImageSlots: 3, cameraAvailable: false, isSample: false)
        #expect(!noCamera[0].isEnabled && noCamera[1].isEnabled)
        #expect(noCamera[1].subtitle == "Up to 3 more")
    }

    // MARK: Camera

    @Test("camera card is 3:4 like the capture and tile, and the reveal grows from the panel")
    func cameraReveal() {
        let bounds = CGRect(x: 0, y: 0, width: 402, height: 874)
        let bottomInset: CGFloat = 15
        let card = AssistantCameraReveal.cardFrame(in: bounds, bottomInset: bottomInset)
        #expect(abs(card.width / card.height - 0.75) < 0.01)
        #expect(abs(card.maxY - (bounds.maxY - bottomInset)) < 0.0001)
        #expect(bounds.contains(card))

        let panel = CGRect(x: 10, y: 600, width: 248, height: 182)
        #expect(AssistantCameraReveal.clipRect(origin: panel, card: card, progress: 0) == panel)
        #expect(AssistantCameraReveal.clipRect(origin: panel, card: card, progress: 1) == card)
    }

    @Test("camera contraction uses the send duration with the usual fallbacks")
    func cameraContractionPlan() {
        let container = CGRect(x: 0, y: 0, width: 402, height: 874)
        let source = CGRect(x: 12, y: 340, width: 378, height: 504)
        let target = CGRect(x: 23, y: 560, width: 102, height: 136)
        let plan = AssistantAttachmentFlightPlan.contraction(source: source, target: target, container: container, reduceMotion: false)
        #expect(plan.style == .flight)
        #expect(plan.motion == .contract)
        #expect(plan.duration == AssistantCameraReveal.contractDuration)
        #expect(plan.duration == AssistantSendPath.duration)
        #expect(AssistantAttachmentFlightPlan.contraction(source: source, target: target, container: container, reduceMotion: true) == .crossfadeOnly)
        #expect(AssistantAttachmentFlightPlan.contraction(source: nil, target: target, container: container, reduceMotion: false) == .crossfadeOnly)
        // The Lightbox scan handoff lands with momentum instead.
        #expect(AssistantAttachmentFlightPlan.momentum(source: source, target: target, container: container, reduceMotion: false).motion == .momentum)
    }

    @Test("camera contraction uses the measured independent axes and keeps the photo within horizontal bounds")
    func cameraContractionTrajectory() {
        let source = CGRect(x: 12, y: 340, width: 378, height: 504)
        let target = CGRect(x: 23, y: 560, width: 102, height: 136)
        #expect(AssistantCameraReveal.contractFrame(from: source, to: target, at: 0) == source)
        #expect(AssistantCameraReveal.contractFrame(from: source, to: target, at: 1) == target)

        let quarter = AssistantCameraReveal.contractFrame(from: source, to: target, at: 0.25)
        let xShare = (quarter.midX - source.midX) / (target.midX - source.midX)
        let yShare = (quarter.midY - source.midY) / (target.midY - source.midY)
        #expect(abs(xShare - 0.8037) < 0.001)
        #expect(abs(yShare - 0.3542) < 0.001)
        #expect(abs(quarter.width / quarter.height - 0.75) < 0.001)

        for step in 0...100 {
            let frame = AssistantCameraReveal.contractFrame(from: source, to: target, at: Double(step) / 100)
            #expect(frame.minX >= min(source.minX, target.minX) - 0.001)
            #expect(frame.maxX <= max(source.maxX, target.maxX) + 0.001)
        }
        #expect(AssistantCameraReveal.contractRadius(from: 34, to: 15, at: 0) == 34)
        #expect(AssistantCameraReveal.contractRadius(from: 34, to: 15, at: 1) == 15)
    }

    // MARK: Image geometry & cache

    @Test("tiles are portrait-aware; sent photos keep their aspect within bounds")
    func imageGeometry() {
        #expect(AssistantImageGeometry.tileSize(for: CGSize(width: 900, height: 1200)) == CGSize(width: 102, height: 136))
        #expect(AssistantImageGeometry.tileSize(for: CGSize(width: 1600, height: 900)) == CGSize(width: 136, height: 136))
        #expect(AssistantImageGeometry.tileSize(for: CGSize(width: 900, height: 2000)) == CGSize(width: 102, height: 136))
        #expect(AssistantImageGeometry.tileSize(for: nil) == CGSize(width: 102, height: 136))

        #expect(AssistantImageGeometry.sentPhotoSize(for: CGSize(width: 900, height: 1200)) == CGSize(width: 120, height: 160))
        #expect(AssistantImageGeometry.sentPhotoSize(for: CGSize(width: 4000, height: 1000)).width == AssistantMotionComposerMetrics.sentPhotoMaximumWidth)
        #expect(AssistantImageGeometry.sentPhotoSize(for: CGSize(width: 100, height: 1000)).width == AssistantMotionComposerMetrics.sentPhotoMinimumWidth)
    }

    @Test("pixel size is read from the image header")
    func pixelSizeFromHeader() throws {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 40), format: format).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 40))
        }
        let data = try #require(image.jpegData(compressionQuality: 0.8))
        #expect(AssistantImageGeometry.pixelSize(of: data) == CGSize(width: 30, height: 40))
        #expect(AssistantImageGeometry.pixelSize(of: Data([0, 1, 2])) == nil)
    }

    @Test("a sent photo inherits its draft thumbnail; the cache stays bounded")
    func imageCache() {
        let cache = AssistantComposerImageCache(capacity: 2)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 3, height: 4)).image { _ in }
        let draft = UUID(), sent = UUID()
        cache.store(.init(thumbnail: image, pixelSize: CGSize(width: 3, height: 4)), for: draft)
        cache.alias(draft, to: sent)
        #expect(cache.entry(for: sent)?.thumbnail === image)
        cache.store(.init(thumbnail: image, pixelSize: .zero), for: UUID())
        #expect(cache.entry(for: draft) == nil)
        #expect(cache.entry(for: sent) != nil)
    }

    // MARK: Debug demo gating

    @Test("composer demo requires UI-test mode and parses its launch options")
    func demoResolution() {
        let ui = ["OFJ_UI_TEST_MODE": "1"]
        #expect(AssistantComposerDemo.resolve(arguments: ["app", "-ofj-composer-demo"], environment: [:]) == nil)
        #expect(AssistantComposerDemo.resolve(arguments: ["app", "-ofj-composer-demo"], environment: ui) == .interactive)
        #expect(AssistantComposerDemo.resolve(arguments: ["app", "-ofj-composer-demo", "autoplay"], environment: ui) == .autoplay)
        #expect(AssistantComposerDemo.resolve(arguments: ["app", "-ofj-composer-demo", "-other"], environment: ui) == .interactive)
        #expect(AssistantComposerDemo.resolve(arguments: ["app"], environment: ui.merging(["OFJ_COMPOSER_DEMO": "1"]) { $1 }) == .interactive)
        #expect(AssistantComposerDemo.resolve(arguments: ["app"], environment: ui.merging(["OFJ_COMPOSER_DEMO": "autoplay"]) { $1 }) == .autoplay)
        #expect(AssistantComposerDemo.resolve(arguments: ["app"], environment: ui) == nil)
    }

    @Test("demo sample photos are deterministic 3:4 images")
    func demoSamples() {
        let first = AssistantComposerDemo.sampleImage(index: 0)
        #expect(first.size == CGSize(width: 900, height: 1200))
        #expect(AssistantComposerDemo.sampleImage(index: 3) === first)
        #expect(AssistantComposerDemo.sampleImage(index: 1) !== first)
    }
}
