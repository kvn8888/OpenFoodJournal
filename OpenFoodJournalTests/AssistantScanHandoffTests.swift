// OpenFoodJournal — Scan → Assistant composer handoff contracts
// AGPL-3.0 License
//
// Fixture-only: generated images, no provider calls, no SwiftData, no
// journal entries. The handoff must never send, scan, or log on its own.

import Foundation
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct AssistantScanHandoffTests {
    // MARK: Fixtures

    nonisolated private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    nonisolated private static let today = Date(timeIntervalSince1970: 1_795_000_000)
    nonisolated private static let yesterday = today.addingTimeInterval(-86_400)

    nonisolated private static func image(_ name: String = "fixture") -> ChatDraftAttachment {
        ChatDraftAttachment(data: Data(name.utf8), mimeType: "image/jpeg", filename: "\(name).jpg")
    }

    nonisolated private static func pdf(_ name: String = "menu") -> ChatDraftAttachment {
        ChatDraftAttachment(data: Data(name.utf8), mimeType: "application/pdf", filename: "\(name).pdf")
    }

    private static func handoff(
        source: AssistantScanHandoffSource = .foodPhoto,
        attachments: [ChatDraftAttachment] = [image("a"), image("b")],
        lead: UUID? = nil,
        logDate: Date = today,
        context: String? = nil
    ) -> AssistantPhotoHandoff {
        AssistantPhotoHandoff(
            source: source,
            attachments: attachments,
            leadAttachmentID: lead,
            logDate: logDate,
            userContext: context,
            now: today,
            calendar: calendar
        )
    }

    // MARK: Gate and sources

    @Test("handoff is available in all builds")
    func featureGate() {
        #expect(AssistantScanHandoffFeature.isEnabled(in: .preview))
        #expect(AssistantScanHandoffFeature.isEnabled(in: .debug))
        #expect(AssistantScanHandoffFeature.isEnabled(in: .release))
    }

    @Test("only Scan Food and Food Label reach the Assistant; barcode stays on Open Food Facts")
    func sourceMapping() {
        #expect(AssistantScanHandoffSource(scanMode: .foodPhoto) == .foodPhoto)
        #expect(AssistantScanHandoffSource(scanMode: .label) == .nutritionLabel)
        #expect(AssistantScanHandoffSource(scanMode: .barcode) == nil)
        #expect(AssistantScanHandoffSource(scanMode: .manual) == nil)
    }

    // MARK: Suggestions

    @Test("food photo suggestions lead with macros and micronutrients")
    func foodSuggestions() {
        let suggestions = Self.handoff(source: .foodPhoto).suggestions
        #expect(suggestions.first?.prompt == "Find macros and micronutrients for this food.")
        #expect(Set(suggestions.map(\.id)).count == suggestions.count)
        #expect(suggestions.allSatisfy { !$0.prompt.contains("journal on") })
    }

    @Test("label suggestions lead with nutrition facts extraction")
    func labelSuggestions() {
        let suggestions = Self.handoff(source: .nutritionLabel).suggestions
        #expect(suggestions.first?.prompt == "Extract nutrition facts from this label.")
        #expect(suggestions.contains { $0.id == "label.micros" })
    }

    @Test("scan context text and a non-today journal date carry into prompts")
    func contextAndDateCarryThrough() {
        let handoff = Self.handoff(logDate: Self.yesterday, context: "  walnut shrimp \n")
        #expect(handoff.userContext == "walnut shrimp")
        let first = handoff.suggestions.first
        #expect(first?.prompt.contains("(walnut shrimp)") == true)
        #expect(first?.prompt.contains("This is for my journal on") == true)
        #expect(handoff.suggestions.last?.prompt.contains("today") == false)
    }

    @Test("blank scan context is dropped instead of producing empty parentheses")
    func blankContext() {
        let handoff = Self.handoff(context: "   ")
        #expect(handoff.userContext == nil)
        #expect(handoff.suggestions.allSatisfy { !$0.prompt.contains("()") })
    }

    // MARK: Payload identity

    @Test("lead attachment defaults to the first photo and rejects foreign IDs")
    func leadAttachment() {
        let a = Self.image("a")
        let b = Self.image("b")
        #expect(Self.handoff(attachments: [a, b]).leadAttachmentID == a.id)
        #expect(Self.handoff(attachments: [a, b], lead: b.id).leadAttachmentID == b.id)
        #expect(Self.handoff(attachments: [a, b], lead: UUID()).leadAttachmentID == a.id)
    }

    // MARK: Router

    @Test("photo handoffs are consume-once and independent of Siri text handoffs")
    func routerConsumeOnce() throws {
        let router = AppNavigationRouter()
        let handoff = Self.handoff()
        router.openAssistant(withPhotos: handoff, environment: .preview)
        #expect(router.pendingAssistantHandoff == nil)
        #expect(router.pendingAssistantPhotoHandoff?.id == handoff.id)

        let taken = try #require(router.takeAssistantPhotoHandoff(into: []))
        #expect(taken.handoff.attachmentIDs == handoff.attachmentIDs)
        #expect(taken.merge.attachments.map(\.id) == handoff.attachmentIDs)
        #expect(router.takeAssistantPhotoHandoff(into: [])?.handoff == nil)

        router.openAssistant(with: "Log a bowl of soup")
        #expect(router.pendingAssistantPhotoHandoff == nil)
        #expect(router.takeAssistantPrompt() == "Log a bowl of soup")
    }

    @Test("Release stages a photo handoff and rejects empty payloads")
    func releaseRouterValidatesPhotos() {
        let router = AppNavigationRouter()
        let handoff = Self.handoff()
        #expect(router.openAssistant(withPhotos: handoff, environment: .release))
        #expect(router.takeAssistantPhotoHandoff(into: [])?.handoff.id == handoff.id)
        #expect(!router.openAssistant(withPhotos: Self.handoff(attachments: []), environment: .release))
        #expect(router.pendingAssistantPhotoHandoff == nil)
    }

    @Test("router keeps queued photos and rejects scans exceeding remaining composer capacity")
    func routerProtectsPendingPhotos() {
        let router = AppNavigationRouter()
        let handoff = Self.handoff()
        router.updateAssistantImageSlots(1)
        #expect(!router.openAssistant(withPhotos: handoff, environment: .preview))
        #expect(router.pendingAssistantPhotoHandoff == nil)
        router.updateAssistantImageSlots(2)
        #expect(router.openAssistant(withPhotos: handoff, environment: .preview))
        #expect(!router.openAssistant(withPhotos: Self.handoff(), environment: .preview))
        #expect(router.takeAssistantPhotoHandoff(into: [])?.handoff.id == handoff.id)
    }

    // MARK: Composer rules

    @Test("an active run, unsent draft, or empty thread keeps the current composer")
    func placement() {
        typealias R = AssistantComposerHandoffReducer
        #expect(R.placement(isStreaming: true, threadHasMessages: true, composerHasContent: false) == .currentComposer)
        #expect(R.placement(isStreaming: false, threadHasMessages: false, composerHasContent: false) == .currentComposer)
        #expect(R.placement(isStreaming: false, threadHasMessages: true, composerHasContent: true) == .currentComposer)
        #expect(R.placement(isStreaming: false, threadHasMessages: true, composerHasContent: false) == .startNewThread)
    }

    @Test("merge appends after existing attachments and skips duplicate IDs")
    func mergeDeduplicates() {
        let existing = Self.image("existing")
        let incoming = Self.image("scan")
        let first = AssistantComposerHandoffReducer.merge([incoming], into: [existing], maximumImages: AssistantImageLimits.maximumImages)
        #expect(first.attachments.map(\.id) == [existing.id, incoming.id])
        #expect(first.addedIDs == [incoming.id])

        let replay = AssistantComposerHandoffReducer.merge([incoming], into: first.attachments, maximumImages: AssistantImageLimits.maximumImages)
        #expect(replay.attachments.map(\.id) == [existing.id, incoming.id])
        #expect(replay.addedIDs.isEmpty)
        #expect(replay.droppedCount == 0)
    }

    @Test("merge honours ten total image slots without counting PDFs; removing one frees a slot")
    func mergeLimit() {
        let staged = [Self.pdf()] + (1...9).map { Self.image("\($0)") }
        let incoming = (10...12).map { Self.image("\($0)") }
        #expect(AssistantImageLimits.remainingSlots(in: staged) == 1)
        let result = AssistantComposerHandoffReducer.merge(incoming, into: staged, maximumImages: AssistantImageLimits.maximumImages)
        #expect(result.addedIDs == [incoming[0].id])
        #expect(result.droppedCount == 2)
        #expect(result.attachments.filter(\.isImage).count == 10)
        #expect(result.attachments.count == 11)
        #expect(AssistantImageLimits.remainingSlots(in: result.attachments) == 0)
        let remaining = Array(result.attachments.dropLast())
        #expect(AssistantImageLimits.remainingSlots(in: remaining) == 1)
        let refill = AssistantComposerHandoffReducer.merge([incoming[1]], into: remaining, maximumImages: AssistantImageLimits.maximumImages)
        #expect(refill.attachments.map(\.id) == remaining.map(\.id) + [incoming[1].id])
    }

    @Test("router stages ten photos only when the whole batch fits")
    func routerTenPhotos() {
        let router = AppNavigationRouter()
        let ten = Self.handoff(attachments: (1...10).map { Self.image("\($0)") })
        let eleven = Self.handoff(attachments: (1...11).map { Self.image("\($0)") })
        #expect(router.assistantRemainingImageSlots == 10)
        #expect(!router.openAssistant(withPhotos: eleven))
        #expect(router.pendingAssistantPhotoHandoff == nil)
        router.updateAssistantImageSlots(9)
        #expect(!router.openAssistant(withPhotos: ten))
        #expect(router.pendingAssistantPhotoHandoff == nil)
        router.updateAssistantImageSlots(10)
        #expect(router.openAssistant(withPhotos: ten))
        #expect(router.takeAssistantPhotoHandoff(into: [])?.handoff.attachmentIDs == ten.attachmentIDs)
    }

    @Test("a stale capacity check retains the whole scan until the current draft has room")
    func staleCapacityRetainsWholeBatch() throws {
        let router = AppNavigationRouter()
        let ten = Self.handoff(attachments: (1...10).map { Self.image("\($0)") })
        // The scan sheet saw an empty composer, then an existing draft photo
        // loaded before the Assistant consumed the handoff.
        #expect(router.openAssistant(withPhotos: ten))
        let pdf = Self.pdf()
        let existing = [pdf, Self.image("late draft photo")]
        #expect(router.takeAssistantPhotoHandoff(into: existing)?.handoff == nil)
        #expect(router.pendingAssistantPhotoHandoff?.attachmentIDs == ten.attachmentIDs)
        // No queued scan can replace the retained batch.
        #expect(!router.openAssistant(withPhotos: Self.handoff()))
        // Removing one draft photo frees all ten slots; the PDF is untouched
        // and all ten scan images stage together in selection order.
        let accepted = try #require(router.takeAssistantPhotoHandoff(into: [pdf]))
        #expect(accepted.handoff.id == ten.id)
        #expect(accepted.merge.droppedCount == 0)
        #expect(accepted.merge.addedIDs == ten.attachmentIDs)
        #expect(accepted.merge.attachments.map(\.id) == [pdf.id] + ten.attachmentIDs)
        #expect(router.pendingAssistantPhotoHandoff == nil)
        #expect(router.takeAssistantPhotoHandoff(into: [])?.handoff == nil)
    }

    @Test("a discard applies only to the waiting scan that was explicitly selected")
    func discardWaitingBatch() {
        let router = AppNavigationRouter()
        let waiting = Self.handoff()
        #expect(router.openAssistant(withPhotos: waiting))
        router.discardAssistantPhotoHandoff(id: UUID())
        #expect(router.pendingAssistantPhotoHandoff?.id == waiting.id)
        router.discardAssistantPhotoHandoff(id: waiting.id)
        #expect(router.pendingAssistantPhotoHandoff == nil)
    }

    @Test("draft keeps user text and otherwise carries scan context")
    func draftRules() {
        #expect(AssistantComposerHandoffReducer.draft(existing: "half portion", userContext: "ramen") == "half portion")
        #expect(AssistantComposerHandoffReducer.draft(existing: "", userContext: "ramen") == "ramen")
        #expect(AssistantComposerHandoffReducer.draft(existing: "  ", userContext: nil) == "  ")
    }

    @Test("a scan suggestion preserves custom draft text and can replace the original scan context")
    func suggestionDraftRules() throws {
        let handoff = Self.handoff(context: "ramen")
        let suggestion = try #require(handoff.suggestions.first)
        let context = AssistantComposerScanContext(
            handoffID: handoff.id, source: handoff.source,
            attachmentIDs: Set(handoff.attachmentIDs), suggestions: handoff.suggestions,
            userContext: handoff.userContext, droppedCount: 0
        )
        typealias R = AssistantComposerHandoffReducer
        #expect(R.applyingSuggestion(suggestion, to: "ramen", context: context) == suggestion.prompt)
        #expect(R.applyingSuggestion(suggestion, to: "Please check the brand", context: context) == "Please check the brand\n\n" + suggestion.prompt)
        #expect(R.applyingSuggestion(suggestion, to: suggestion.prompt, context: context) == suggestion.prompt)
    }

    @Test("VoiceOver announcement reports added and dropped photos")
    func announcement() {
        let text = AssistantComposerHandoffReducer.announcement(addedCount: 2, droppedCount: 1)
        #expect(text.contains("2 photos added"))
        #expect(text.contains("1 not added"))
        #expect(!AssistantComposerHandoffReducer.announcement(addedCount: 1, droppedCount: 0).contains("not added"))
    }

    @Test("scan context is visible only while one of its photos is still staged")
    func contextVisibility() {
        let scan = Self.image("scan")
        let other = Self.image("other")
        let context = AssistantComposerScanContext(
            handoffID: UUID(), source: .foodPhoto, attachmentIDs: [scan.id], suggestions: [], userContext: nil, droppedCount: 0
        )
        #expect(context.isVisible(with: [other, scan]))
        #expect(!context.isVisible(with: [other]))
    }

    // MARK: Encoding

    @Test("encoder produces upright, capped JPEG uploads with stable lead identity")
    func encoder() async throws {
        let large = AssistantScanHandoffFixture.image(seed: 0, size: CGSize(width: 2400, height: 1800))
        let small = AssistantScanHandoffFixture.image(seed: 1)
        let payload = await AssistantPhotoHandoffEncoder.prepare(images: [small, large], leadIndex: 1)

        #expect(payload.attachments.count == 2)
        #expect(payload.attachments.allSatisfy { $0.mimeType == "image/jpeg" && $0.isImage })
        #expect(payload.leadAttachmentID == payload.attachments[1].id)
        #expect(payload.transitionSnapshot != nil)

        let decoded = try #require(UIImage(data: payload.attachments[1].data)?.cgImage)
        #expect(max(decoded.width, decoded.height) == Int(AssistantPhotoHandoffEncoder.maxUploadDimension))
        let snapshot = try #require(payload.transitionSnapshot?.cgImage)
        #expect(max(snapshot.width, snapshot.height) <= Int(AssistantPhotoHandoffEncoder.snapshotDimension))
    }

    @Test("ten photo encodes preserve order while eleven or an invalid image fails atomically")
    func encodeTenPhotos() async throws {
        let images = (0..<10).map { AssistantScanHandoffFixture.image(seed: $0, size: CGSize(width: 140, height: 200)) }
        let payload = await AssistantPhotoHandoffEncoder.prepare(images: images, leadIndex: 9)
        #expect(payload.attachments.map(\.filename) == (1...10).map { "scan-photo-\($0).jpg" })
        #expect(payload.leadAttachmentID == payload.attachments.last?.id)
        #expect(Set(payload.attachments.map(\.id)) == Set(payload.transitionSnapshots.keys))
        let oversized = await AssistantPhotoHandoffEncoder.prepare(images: images + [images[0]], leadIndex: 0)
        #expect(oversized.attachments.isEmpty)
        let invalid = await AssistantPhotoHandoffEncoder.prepare(images: [images[0], UIImage()], leadIndex: 0)
        #expect(invalid.attachments.isEmpty)
    }

    @Test("library review image dimensions are bounded with aspect ratio intact")
    func boundedReviewImage() throws {
        let source = AssistantScanHandoffFixture.image(seed: 0, size: CGSize(width: 2700, height: 1800))
        let bytes = try #require(source.jpegData(compressionQuality: 0.9))
        let image = try #require(AssistantImageLimits.reviewImage(from: bytes)?.cgImage)
        #expect(max(image.width, image.height) <= Int(AssistantImageLimits.maximumReviewDimension))
        #expect(abs(Double(image.width) / Double(image.height) - 1.5) < 0.01)
    }

    // MARK: Transition plan

    @Test("Reduce Motion and unusable or clipped geometry fall back to a direct reveal")
    func flightFallbacks() {
        let screen = CGRect(x: 0, y: 0, width: 402, height: 874)
        let source = CGRect(x: 40, y: 200, width: 320, height: 240)
        let target = CGRect(x: 16, y: 700, width: 64, height: 64)
        typealias Plan = AssistantAttachmentFlightPlan

        #expect(Plan.momentum(source: source, target: target, container: screen, reduceMotion: true).style == .crossfade)
        #expect(Plan.momentum(source: source, target: nil, container: screen, reduceMotion: false).style == .crossfade)
        #expect(Plan.momentum(source: nil, target: target, container: screen, reduceMotion: false).style == .crossfade)
        #expect(Plan.momentum(source: source, target: .zero, container: screen, reduceMotion: false).style == .crossfade)
        let offscreen = target.offsetBy(dx: 0, dy: 2_000)
        #expect(Plan.momentum(source: source, target: offscreen, container: screen, reduceMotion: false).style == .crossfade)
        // A composer tile scrolled partly out of the strip is revealed, not
        // flown to a clipped position.
        let clipped = CGRect(x: 380, y: 700, width: 102, height: 136)
        #expect(Plan.momentum(source: source, target: clipped, container: screen, reduceMotion: false).style == .crossfade)
        let nanRect = CGRect(x: CGFloat.nan, y: 0, width: 64, height: 64)
        #expect(Plan.momentum(source: source, target: nanRect, container: screen, reduceMotion: false).style == .crossfade)
    }

    @Test("a momentum flight lets the springs set its duration and ends exactly on the tile")
    func flightPlan() {
        let screen = CGRect(x: 0, y: 0, width: 440, height: 956)
        let source = CGRect(x: 16, y: 120, width: 408, height: 522)
        let target = CGRect(x: 29, y: 640, width: 102, height: 136)
        let plan = AssistantAttachmentFlightPlan.momentum(source: source, target: target, container: screen, reduceMotion: false)

        #expect(plan.style == .flight)
        #expect(plan.motion == .momentum)
        #expect(plan.target == target)
        #expect(plan.duration == AssistantMomentumLanding.duration(from: source, to: target))
        #expect(plan.duration > 0.5 && plan.duration < 0.8)

        let keyframes = plan.keyframes(sourceRadius: 34, targetRadius: 15)
        #expect(keyframes.keyTimes.first == 0)
        #expect(keyframes.keyTimes.last == 1)
        #expect(zip(keyframes.keyTimes, keyframes.keyTimes.dropFirst()).allSatisfy { $0 < $1 })
        #expect(keyframes.frames.first == source)
        #expect(keyframes.frames.last == target)
        #expect(keyframes.radii.first == 34)
        #expect(keyframes.radii.last == 15)
        // Dense enough for Core Animation's linear interpolation to keep the
        // sampled velocity (≈120 Hz).
        #expect(Double(keyframes.frames.count) >= plan.duration * 115)
    }

    @Test("target frames must repeat before the flight starts")
    func frameStability() {
        let rect = CGRect(x: 16, y: 700, width: 64, height: 64)
        #expect(AssistantAttachmentFlightPlan.isStable(rect, rect.offsetBy(dx: 0.2, dy: 0)))
        #expect(!AssistantAttachmentFlightPlan.isStable(rect, rect.offsetBy(dx: 0, dy: 12)))
        #expect(!AssistantAttachmentFlightPlan.isStable(nil, rect))
        #expect(!AssistantAttachmentFlightPlan.isStable(.zero, .zero))
    }

    // MARK: Coordinator state

    @Test("without a staged flight the composer tile is never concealed")
    func coordinatorWithoutStage() {
        let coordinator = AssistantAttachmentTransitionCoordinator()
        coordinator.land(handoffID: UUID(), on: UUID())
        #expect(coordinator.concealedAttachmentIDs.isEmpty)
        #expect(coordinator.phase == .idle)
    }

    @Test("Reduce Motion or a missing source anchor reveals the tile immediately")
    func coordinatorFallbackReveal() {
        let coordinator = AssistantAttachmentTransitionCoordinator()
        coordinator.reduceMotion = { true }
        let handoffID = UUID()
        coordinator.stage(handoffID: handoffID, snapshot: AssistantScanHandoffFixture.image(seed: 0), cornerRadius: 16)
        #expect(coordinator.phase == .staged(handoffID: handoffID))

        coordinator.land(handoffID: UUID(), on: UUID())
        #expect(coordinator.phase == .staged(handoffID: handoffID), "a different handoff must not consume this stage")

        coordinator.land(handoffID: handoffID, on: UUID())
        #expect(coordinator.concealedAttachmentIDs.isEmpty)
        #expect(coordinator.phase == .idle)
    }

    @Test("cancel always returns to idle with nothing concealed")
    func coordinatorCancel() {
        let coordinator = AssistantAttachmentTransitionCoordinator()
        coordinator.reduceMotion = { false }
        let handoffID = UUID()
        coordinator.stage(handoffID: handoffID, snapshot: nil, cornerRadius: 16)
        coordinator.cancel()
        #expect(coordinator.phase == .idle)
        #expect(coordinator.concealedAttachmentIDs.isEmpty)
        coordinator.cancel()
        #expect(coordinator.phase == .idle)
    }

    // MARK: Debug fixture

    @Test("debug launch fixture parses its source and builds a two-photo handoff")
    func debugFixture() {
        #expect(AssistantScanHandoffFixture.requestedSource(arguments: ["app"]) == nil)
        #expect(AssistantScanHandoffFixture.requestedSource(arguments: ["app", "-ofj-fixture-scan-handoff"]) == .foodPhoto)
        #expect(AssistantScanHandoffFixture.requestedSource(arguments: ["app", "-ofj-fixture-scan-handoff", "label"]) == .nutritionLabel)
        let handoff = AssistantScanHandoffFixture.handoff(source: .nutritionLabel)
        #expect(handoff.attachments.count == 2)
        #expect(handoff.source == .nutritionLabel)
    }
}
