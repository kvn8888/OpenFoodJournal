#if DEBUG
import Foundation
import Testing
import UIKit
@testable import OpenFoodJournal

@MainActor
struct AssistantLivePackageTests {
    private func panel(_ text: String) -> String {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 460, height: 180))
        return renderer.pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 460, height: 180))
            (text as NSString).draw(at: CGPoint(x: 12, y: 16), withAttributes: [
                .font: UIFont.systemFont(ofSize: 19), .foregroundColor: UIColor.black
            ])
        }.base64EncodedString()
    }

    @Test func frontAndIngredientsAreReviewedBeforeLoggingThenVoiceContinues() async throws {
        let harness = try ChatTestHarness(automaticallyDecidesPermissions: false)
        let thread = harness.makeThread()
        harness.insertMessage(.user, text: "One package for lunch", into: thread)
        harness.insertMessage(.model, text: "Please show both sides.", into: thread)
        let camera = AssistantLiveCamera()
        camera.phase = .connecting
        camera.receive([:], type: "session.started")
        camera.receive(["on": true, "epoch": 1], type: "video")
        let front = panel("Fictional Orchard Oats\nOne pack")
        let back = panel("Ingredients: oats, apples\nPer pack: 180 kcal, protein 5 g\nCarbs 31 g, fat 4 g, iron 2 mg")
        for image in [front, back] {
            camera.receive(["epoch": 1, "data": image], type: "frame")
        }
        #expect(camera.frames.count == 2)
        #expect(harness.proxy.turns.isEmpty)
        #expect(thread.safeMessages.flatMap(\.safeAttachments).isEmpty)
        let live = AssistantLiveTurn(service: harness.service)
        let images = camera.frames
        harness.enqueueToolCall("log_entry", args: .object([
            "name": .string("Fictional Orchard Oats"), "meal": .string("Lunch"),
            "calories": .number(180), "protein": .number(5), "carbs": .number(31), "fat": .number(4),
            "serving_description": .string("One pack"), "date": .string("2026-07-20"),
            "micronutrients": .array([.object(["name": .string("Iron"), "value": .number(2), "unit": .string("mg")])])
        ]))
        let job = Task { @MainActor in
            try await live.submit(id: "package", reviewedText: "Log it", images: images, thread: thread)
        }
        defer { live.close() }
        for _ in 0..<300 where harness.service.pendingPermission == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.service.pendingPermission?.toolName == "log_entry")
        #expect(harness.nutritionStore.fetchAllEntries().isEmpty)
        harness.service.resolvePermission(.approved)
        _ = try await job.value
        let request = try #require(harness.proxy.turns.first?.request)
        #expect(request.systemPrompt.contains("Daily goals:"))
        let parts = request.messages.flatMap(\.parts)
        #expect(parts.contains(.text("One package for lunch")))
        let selected = parts.compactMap { part -> Data? in
            if case .attachment(let photo) = part { return photo.data }
            return nil
        }
        #expect(selected == images.map(\.data))
        let entry = try #require(harness.nutritionStore.fetchAllEntries().first)
        #expect(entry.micronutrients["iron"]?.value == 2)
        #expect(entry.micronutrients.count == 1)
        camera.frames = []
        camera.receive(["on": false, "epoch": 2], type: "video")
        camera.receive(["epoch": 1, "data": front], type: "frame")
        camera.receive(["delta": "What did I log?"], type: "session.input_transcript.delta")
        #expect(camera.frames.isEmpty && !camera.video && !camera.muted)
        #expect(camera.spoken == "What did I log?")
        harness.proxy.enqueue(ChatModelTurn(text: "One pack."))
        _ = try await live.submit(id: "voice", reviewedText: camera.spoken, images: [], thread: thread)
        let followUp = try #require(thread.safeMessages.last { $0.role == .user })
        #expect(followUp.text == "What did I log?")
        #expect(harness.proxy.turns.last?.request.systemPrompt.contains("historical") == true)
        #expect(harness.service.liveTurnContext == nil)
        #expect(followUp.safeAttachments.isEmpty)
        camera.receive(["on": true, "epoch": 3], type: "video")
        camera.receive(["epoch": 1, "data": back], type: "frame")
        #expect(camera.frames.isEmpty)
    }
}
#endif
