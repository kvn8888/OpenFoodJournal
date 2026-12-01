// OpenFoodJournal — Assistant composer motion demo (Debug only)
// AGPL-3.0 License
//
// A deterministic path for recording the composer on a cloud simulator with
// no camera, no Photos access, no user data, and no provider request:
//
//   OFJ_UI_TEST_MODE=1   (required: in-memory store + scripted UI-test proxy)
//   launch argument      -ofj-composer-demo [interactive|autoplay]
//   or environment       OFJ_COMPOSER_DEMO=1|interactive|autoplay
//
// The demo drives the *production* composer: Take Photo opens the real
// camera surface fed by a generated sample image, Photo Library stages a
// generated sample, and sends go through ChatService into the existing
// `AssistantUITestModelProxy`. Autoplay presses the same controls a person
// would, in order. Nothing here is compiled into Preview or Release.

import SwiftUI
import UIKit
#if DEBUG
import SwiftData
#endif

enum AssistantComposerDemo {
    enum Mode: String, Equatable {
        case interactive
        case autoplay
        case menuReview
        /// Synthetic multi-day history for the previous-chats sidebar, day
        /// headers, send-time peek, and camera-to-keyboard focus.
        case history
        case activity
    }

    static let launchArgument = "-ofj-composer-demo"
    static let environmentKey = "OFJ_COMPOSER_DEMO"

    static var isActive: Bool { mode != nil }

    #if DEBUG
    static let mode: Mode? = resolve(
        arguments: ProcessInfo.processInfo.arguments,
        environment: ProcessInfo.processInfo.environment
    )
    #else
    static let mode: Mode? = nil
    #endif

    /// The demo only exists on top of the UI-test launch mode, which is what
    /// guarantees an in-memory store and the network-free scripted proxy.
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

    /// Simulated provider latency so the streaming → Stop state is visible
    /// on video. Applies only inside the scripted UI-test proxy.
    static let responseDelay: Duration = .milliseconds(1600)
}

#if DEBUG
extension AssistantComposerDemo {
    /// Opt-in, in-memory transcript for native context-menu previews and Temporary Chat regressions.
    static func menuReviewThread(in context: ModelContext) -> ChatThread {
        precondition(context.container.configurations.allSatisfy(\.isStoredInMemoryOnly))
        let thread = ChatThread(title: "Lunch at home")
        context.insert(thread)
        let turns: [(ChatRole, String)] = [
            (.user, "I have rice, carrots and peas left from dinner. What could I do with them?"),
            (.model, "A warm grain bowl would work well. Heat the vegetables in a little oil, then stir in the rice. A squeeze of lemon will brighten the flavors."),
            (.user, "Here are two photos of my bowl. What should I add to the journal?"),
            (.model, "Start with the rice, carrots and peas. Add each ingredient separately so you can adjust the portions later. If you cooked the vegetables with oil, include that too."),
        ]
        for (index, turn) in turns.enumerated() {
            let message = ChatMessage(role: turn.0, text: turn.1)
            message.transcriptOrdinal = Int64(index + 1)
            context.insert(message)
            message.thread = thread
            if index == 2 {
                for photo in 0..<2 {
                    guard let data = sampleImage(index: photo).jpegData(compressionQuality: 0.8) else { continue }
                    let attachment = ChatAttachment(data: data, mimeType: "image/jpeg", filename: "lunch-\(photo).jpg")
                    context.insert(attachment)
                    attachment.message = message
                }
            }
        }
        return thread
    }

    /// Opt-in, in-memory history spanning several days (including a thread
    /// that crosses midnight), so the sidebar sections, day headers and
    /// send-time peek can be recorded without user data or a network.
    /// Returns the thread to open first: the one that crosses midnight.
    static func historyThreads(in context: ModelContext, now: Date = Date(), calendar: Calendar = .autoupdatingCurrent) -> ChatThread {
        precondition(context.container.configurations.allSatisfy(\.isStoredInMemoryOnly))
        let today = calendar.startOfDay(for: now)
        func at(daysAgo: Int, _ hour: Int, _ minute: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
        }
        func thread(_ title: String, _ turns: [(ChatRole, String, Date)], photoTurn: Int? = nil) -> ChatThread {
            let thread = ChatThread(title: title)
            context.insert(thread)
            for (index, turn) in turns.enumerated() {
                let message = ChatMessage(role: turn.0, text: turn.1, timestamp: turn.2)
                message.transcriptOrdinal = Int64(index + 1)
                context.insert(message)
                message.thread = thread
                if index == photoTurn, let data = sampleImage(index: 1).jpegData(compressionQuality: 0.8) {
                    let attachment = ChatAttachment(data: data, mimeType: "image/jpeg", filename: "dinner.jpg")
                    context.insert(attachment)
                    attachment.message = message
                }
            }
            thread.createdAt = turns.first?.2 ?? now
            thread.updatedAt = turns.last?.2 ?? now
            return thread
        }

        _ = thread("Holiday baking swaps", [
            (.user, "Can I swap half the butter in shortbread for Greek yogurt?", at(daysAgo: 46, 15, 10)),
            (.model, "You can, but expect a softer, more cake-like cookie. Try a quarter first.", at(daysAgo: 46, 15, 11)),
        ])
        _ = thread("Sodium on takeout days", [
            (.user, "How much sodium was in Friday's ramen?", at(daysAgo: 12, 20, 4)),
            (.model, "About 1,900 mg, roughly 80% of your daily limit.", at(daysAgo: 12, 20, 5)),
        ])
        _ = thread("Hydration and electrolytes", [
            (.user, "Do I need electrolytes after a 40 minute run?", at(daysAgo: 5, 7, 32)),
            (.model, "Usually water is enough for under an hour unless it is very hot.", at(daysAgo: 5, 7, 33)),
        ])
        _ = thread("Protein goal planning", [
            (.user, "I keep missing my protein goal at breakfast.", at(daysAgo: 3, 8, 10)),
            (.model, "Greek yogurt with oats gets you about 30 g. Eggs on toast is around 20 g.", at(daysAgo: 3, 8, 11)),
            (.user, "What about dinner, can it make up the gap?", at(daysAgo: 2, 19, 45)),
            (.model, "Yes. A 150 g chicken breast adds roughly 45 g of protein.", at(daysAgo: 2, 19, 46)),
        ])
        let midnight = thread("Late-night snack check", [
            (.user, "Was a bowl of cereal at midnight a bad idea?", at(daysAgo: 1, 23, 52)),
            (.model, "Not at all. It fits inside today's calories with room to spare.", at(daysAgo: 1, 23, 53)),
            (.user, "Should it count toward yesterday or today?", at(daysAgo: 0, 0, 6)),
            (.model, "Today. Your dinner window ends at 2 AM, so it lands in today's journal.", at(daysAgo: 0, 0, 7)),
        ])
        let recent = now.addingTimeInterval(-38 * 60)
        _ = thread("Rice bowl leftovers", [
            (.user, "Here's my bowl. How should I log it?", recent),
            (.model, "Log the rice, carrots and peas separately so you can adjust portions later.", recent.addingTimeInterval(60)),
        ], photoTurn: 0)
        try? context.save()
        return midnight
    }

    static func activityThread(in context: ModelContext) -> ChatThread {
        let thread = ChatThread(title: "Pumpkin pie")
        let run = ChatAgentRun(providerID: "demo", modelID: "demo")
        context.insert(thread)
        context.insert(run)
        run.thread = thread
        run.createdAt = Date.now.addingTimeInterval(-12)
        run.setPhase(.completed)
        run.state = .completed
        var ordinal: Int64 = 0
        func append(_ role: ChatRole, _ text: String, record: ChatToolRecord? = nil) {
            let message = ChatMessage(role: role, text: text)
            ordinal += 1
            message.transcriptOrdinal = ordinal
            message.thread = thread
            message.runID = run.id
            if let record { message.setToolRecord(record) }
            context.insert(message)
        }
        append(.user, "Find Costco pumpkin pie and log a 152 g slice.")
        let actions = [
            ("search_food_bank", "Searched Saved Foods for Costco pumpkin pie"),
            ("web_search", "Searched the web for Kirkland Signature pumpkin pie"),
            ("web_search", "Searched for the nutrition label"),
            ("save_food", "Saved Pumpkin Pie to Saved Foods"),
            ("log_saved_food", "Logged a 152 g slice")
        ]
        for (index, action) in actions.enumerated() {
            for status: ChatToolRecord.Status in [.queued, .completed] {
                let record = ChatToolRecord(callID: "demo-\(index)", runID: run.id, name: action.0,
                                            argsJSON: "{}", resultJSON: "{}", status: status, summary: action.1)
                append(.tool, action.1, record: record)
            }
        }
        append(.model, "Saved Costco pumpkin pie to Saved Foods and logged a 152 g slice as a snack.")
        try? context.save()
        return thread
    }

    /// Generated 3:4 meal photo (same aspect as the camera card and draft
    /// tile). Deterministic per index; contains no real or personal imagery.
    static func sampleImage(index: Int) -> UIImage {
        let variant = ((index % 3) + 3) % 3
        if let cached = sampleCache[variant] { return cached }
        let image = drawSample(variant: variant)
        sampleCache[variant] = image
        return image
    }

    private static var sampleCache: [Int: UIImage] = [:]

    private static func drawSample(variant: Int) -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let tables: [(UIColor, UIColor)] = [
                (UIColor(red: 0.69, green: 0.74, blue: 0.67, alpha: 1), UIColor(red: 0.84, green: 0.84, blue: 0.76, alpha: 1)),
                (UIColor(red: 0.77, green: 0.68, blue: 0.58, alpha: 1), UIColor(red: 0.90, green: 0.84, blue: 0.74, alpha: 1)),
                (UIColor(red: 0.62, green: 0.69, blue: 0.76, alpha: 1), UIColor(red: 0.82, green: 0.86, blue: 0.88, alpha: 1)),
            ]
            let (dark, light) = tables[variant]
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: [dark.cgColor, light.cgColor, dark.cgColor] as CFArray,
                locations: [0, 0.55, 1]
            ) {
                cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
            // Table grain.
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.12).cgColor)
            cg.setLineWidth(3)
            for row in 0..<9 {
                let y = CGFloat(row) * 150 + 60
                cg.move(to: CGPoint(x: 0, y: y))
                cg.addLine(to: CGPoint(x: size.width, y: y - 90))
            }
            cg.strokePath()

            // Plate, slightly rotated per variant like a different angle.
            cg.saveGState()
            cg.translateBy(x: size.width / 2, y: size.height * 0.52)
            cg.rotate(by: CGFloat(variant - 1) * 0.14)
            cg.setShadow(offset: CGSize(width: 10, height: 26), blur: 40, color: UIColor.black.withAlphaComponent(0.32).cgColor)
            UIColor(red: 0.97, green: 0.96, blue: 0.92, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: -380, y: -395, width: 760, height: 790)).fill()
            cg.setShadow(offset: .zero, blur: 0, color: nil)
            UIColor(red: 0.92, green: 0.90, blue: 0.84, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: -330, y: -345, width: 660, height: 690)).fill()

            // Grain (rice), greens, protein — macro-palette friendly.
            UIColor(red: 0.95, green: 0.89, blue: 0.74, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: -270, y: -250, width: 300, height: 330)).fill()
            UIColor(red: 0.33, green: 0.50, blue: 0.27, alpha: 1).setFill()
            for (x, y, r) in [(60.0, -230.0, 46.0), (120, -180, 52), (170, -110, 48), (90, -120, 40), (200, -40, 44)] {
                UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
            UIColor(red: 0.55, green: 0.70, blue: 0.38, alpha: 1).setFill()
            for (x, y, r) in [(70.0, -240.0, 18.0), (130, -190, 20), (175, -120, 17), (205, -50, 16)] {
                UIBezierPath(ovalIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)).fill()
            }
            UIColor(red: 0.78, green: 0.49, blue: 0.24, alpha: 1).setFill()
            for (x, y) in [(-120.0, 90.0), (-10, 60), (90, 110), (-70, 190), (40, 200), (150, 210)] {
                let piece = UIBezierPath(roundedRect: CGRect(x: x - 55, y: y - 38, width: 110, height: 76), cornerRadius: 22)
                piece.apply(CGAffineTransform(rotationAngle: CGFloat(x + y) / 300))
                piece.fill()
            }
            UIColor(red: 0.91, green: 0.55, blue: 0.29, alpha: 1).setFill()
            for (x, y) in [(170.0, 40.0), (230, 120)] {
                UIBezierPath(roundedRect: CGRect(x: x - 34, y: y - 22, width: 68, height: 44), cornerRadius: 10).fill()
            }
            cg.restoreGState()
        }
    }
}
#endif
