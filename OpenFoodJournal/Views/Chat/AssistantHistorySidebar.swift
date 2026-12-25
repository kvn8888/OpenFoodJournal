// OpenFoodJournal — Assistant previous-chats sidebar (Preview/Debug only)
// AGPL-3.0 License
//
// A full-screen history surface over the Assistant. The chat behind it
// blurs and fades in place as the sidebar's content rises out of its own
// blur from a short leading offset; one progress value (0 closed … 1 open)
// drives every property, so a finger can scrub it, reverse it, or let go
// and hand its velocity to a spring.
//
// Gestures (see `AssistantTranscriptGesture`):
//   • a trailing-ward swipe from the leading edge, or anywhere on the
//     transcript, opens the sidebar;
//   • a leading-ward drag inside the transcript peeks at send times;
//   • a leading-ward swipe anywhere on the open sidebar closes it.
// Direction decides between the two transcript gestures, so neither one
// depends on hitting a narrow edge strip. Vertical scrolling, horizontally
// scrolling content, context menus, and the composer keep their touches.
//
// Every action works on the real SwiftData threads: open, new chat, search,
// rename, regenerate title, and delete with confirmation.

import SwiftData
import SwiftUI
import UIKit

// MARK: - Motion

nonisolated enum AssistantSidebarMotion {
    /// Leading strip reserved for opening the sidebar from the edge.
    static let edgeWidth: CGFloat = 28
    /// Horizontal dominance a pan needs before it is treated as a swipe.
    static let horizontalBias: CGFloat = 1.2
    /// A release faster than this decides the direction on its own.
    static let flickVelocity: CGFloat = 550
    /// Seconds of travel projected from the release velocity.
    static let projectionTime: CGFloat = 0.12

    /// Finger travel for a full open; shorter than the screen so a
    /// comfortable thumb swipe completes it.
    static func travel(forWidth width: CGFloat) -> CGFloat {
        guard width.isFinite, width > 0 else { return 280 }
        return min(max(width * 0.68, 180), 320)
    }

    static func progress(from start: CGFloat, translation: CGFloat, travel: CGFloat) -> CGFloat {
        guard travel > 0, translation.isFinite else { return min(max(start, 0), 1) }
        return min(max(start + translation / travel, 0), 1)
    }

    /// Where a release settles. A flick wins outright; otherwise the
    /// progress projected a little ahead by the velocity decides, so
    /// reversing before letting go cancels.
    static func settlesOpen(progress: CGFloat, velocity: CGFloat, travel: CGFloat) -> Bool {
        if abs(velocity) >= flickVelocity { return velocity > 0 }
        let projected = progress + (travel > 0 ? velocity / travel : 0) * projectionTime
        return projected >= 0.5
    }

    /// Spring that continues the finger's velocity. SwiftUI's initial
    /// velocity is relative to the remaining distance.
    static func initialVelocity(progress: CGFloat, target: CGFloat, velocity: CGFloat, travel: CGFloat) -> Double {
        let remaining = target - progress
        guard abs(remaining) > 0.001, travel > 0, velocity.isFinite else { return 0 }
        let relative = Double((velocity / travel) / remaining)
        return min(max(relative, -4), 14)
    }

    static func settleAnimation(progress: CGFloat, target: CGFloat, velocity: CGFloat, travel: CGFloat, reduceMotion: Bool) -> Animation {
        if reduceMotion { return .easeOut(duration: 0.18) }
        return .interpolatingSpring(
            duration: 0.34,
            bounce: 0,
            initialVelocity: initialVelocity(progress: progress, target: target, velocity: velocity, travel: travel)
        )
    }

    /// Button, row tap, and escape: the reference's ~250 ms ease.
    static func toggleAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeOut(duration: 0.18) : .smooth(duration: 0.3)
    }

    // Visual mapping, sampled from the reference: the chat blurs and fades
    // to a faint ghost in place; the sidebar comes out of a blur from
    // ~26 pt to the leading side; the bottom bar lands last.
    static func chatBlur(_ p: CGFloat) -> CGFloat { 20 * clamp(p) }
    static func chatOpacity(_ p: CGFloat) -> Double { 1 - 0.74 * Double(clamp(p)) }
    static func frostOpacity(_ p: CGFloat) -> Double { 0.6 * Double(clamp(p)) }
    static func contentOpacity(_ p: CGFloat) -> Double { smoothstep(0.08, 0.8, p) }
    static func contentOffset(_ p: CGFloat, reduceMotion: Bool) -> CGFloat { reduceMotion ? 0 : -26 * (1 - clamp(p)) }
    static func contentBlur(_ p: CGFloat, reduceMotion: Bool) -> CGFloat { reduceMotion ? 0 : 10 * (1 - clamp(p)) }
    static func barProgress(_ p: CGFloat) -> Double { smoothstep(0.4, 1, p) }

    static func clamp(_ p: CGFloat) -> CGFloat { p.isFinite ? min(max(p, 0), 1) : 0 }

    static func smoothstep(_ lower: CGFloat, _ upper: CGFloat, _ p: CGFloat) -> Double {
        let t = clamp((clamp(p) - lower) / (upper - lower))
        return Double(t * t * (3 - 2 * t))
    }
}

// MARK: - Transcript gesture arbitration

nonisolated enum AssistantTranscriptGesture: Equatable {
    case sidebar
    case timestamps

    /// Decides what a horizontal pan on the chat means, in leading/trailing
    /// terms so right-to-left layouts mirror it.
    /// - Parameters:
    ///   - towardTrailing: the finger is moving toward the trailing edge.
    ///   - leadingInset: distance of the touch-down from the leading edge.
    static func resolve(towardTrailing: Bool, leadingInset: CGFloat, timestampsAvailable: Bool) -> Self? {
        if towardTrailing { return .sidebar }
        // Leading-ward from the edge strip is not a peek; leave it alone.
        guard leadingInset > AssistantSidebarMotion.edgeWidth, timestampsAvailable else { return nil }
        return .timestamps
    }
}

/// A one-finger horizontal pan that only claims touches moving mostly
/// sideways. Vertical scroll views wait for it to fail (it fails the moment
/// the motion is vertical), and content that scrolls horizontally keeps
/// its own touches.
struct AssistantHorizontalPan: UIGestureRecognizerRepresentable {
    struct Value {
        /// Positive toward the trailing edge.
        var translation: CGFloat
        var velocity: CGFloat
    }

    /// Whether to claim a pan, given its direction and how far from the
    /// leading edge it started.
    var shouldBegin: (_ towardTrailing: Bool, _ leadingInset: CGFloat) -> Bool
    var onBegan: (_ towardTrailing: Bool, _ leadingInset: CGFloat) -> Void
    var onChanged: (Value) -> Void
    var onEnded: (Value) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.parent = self
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard let view = recognizer.view else { return }
        let sign: CGFloat = Coordinator.isRightToLeft(view) ? -1 : 1
        let value = Value(
            translation: recognizer.translation(in: view).x * sign,
            velocity: recognizer.velocity(in: view).x * sign
        )
        switch recognizer.state {
        case .began:
            let (towardTrailing, inset) = Coordinator.describe(recognizer, in: view)
            onBegan(towardTrailing, inset)
            onChanged(value)
        case .changed:
            onChanged(value)
        case .ended:
            onEnded(value)
        case .cancelled, .failed:
            onEnded(Value(translation: value.translation, velocity: 0))
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: AssistantHorizontalPan

        init(parent: AssistantHorizontalPan) {
            self.parent = parent
        }

        static func isRightToLeft(_ view: UIView) -> Bool {
            view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        }

        /// Direction of travel and the touch-down distance from the
        /// leading edge of the window.
        static func describe(_ pan: UIPanGestureRecognizer, in view: UIView) -> (Bool, CGFloat) {
            let window = view.window
            let location = pan.location(in: window)
            let translation = pan.translation(in: view)
            let velocity = pan.velocity(in: view)
            let dx = abs(velocity.x) > 1 ? velocity.x : translation.x
            let startX = location.x - translation.x
            let width = window?.bounds.width ?? view.bounds.width
            if isRightToLeft(view) {
                return (dx < 0, width - startX)
            }
            return (dx > 0, startX)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return false }
            let velocity = pan.velocity(in: view)
            let translation = pan.translation(in: view)
            let motion = abs(velocity.x) + abs(velocity.y) > 1 ? velocity : translation
            guard abs(motion.x) > abs(motion.y) * AssistantSidebarMotion.horizontalBias else { return false }
            if Self.touchesHorizontalScroller(at: pan.location(in: view), in: view) { return false }
            let (towardTrailing, inset) = Self.describe(pan, in: view)
            return parent.shouldBegin(towardTrailing, inset)
        }

        /// Vertical scroll views wait for this pan to fail. It fails as soon
        /// as the movement reads as vertical, so scrolling starts on time.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            guard otherGestureRecognizer is UIPanGestureRecognizer,
                  let scrollView = otherGestureRecognizer.view as? UIScrollView
            else { return false }
            return !Self.scrollsHorizontally(scrollView)
        }

        static func scrollsHorizontally(_ scrollView: UIScrollView) -> Bool {
            scrollView.isScrollEnabled
                && scrollView.contentSize.width > scrollView.bounds.width + 1
        }

        /// Citation rows, attachment strips and other sideways scrollers
        /// keep their own horizontal touches.
        static func touchesHorizontalScroller(at point: CGPoint, in view: UIView) -> Bool {
            var candidate = view.hitTest(point, with: nil)
            while let current = candidate, current !== view {
                if let scrollView = current as? UIScrollView, scrollsHorizontally(scrollView) {
                    return true
                }
                candidate = current.superview
            }
            return false
        }
    }
}

/// Attaches the pan only where the feature is enabled, leaving Release's
/// view tree untouched. `enabled` is a build constant, so the branch never
/// flips at runtime and never resets the content's identity.
struct AssistantOptionalGesture: ViewModifier {
    let enabled: Bool
    let gesture: AssistantHorizontalPan

    func body(content: Content) -> some View {
        if enabled {
            content.gesture(gesture)
        } else {
            content
        }
    }
}

// MARK: - Sections and search

nonisolated enum AssistantSidebarSections {
    enum Bucket: Hashable {
        case today
        case yesterday
        case previousWeek
        case previousMonth
        /// First day of an older calendar month.
        case month(Date)
    }

    struct Section: Equatable {
        let bucket: Bucket
        let ids: [UUID]
    }

    /// Groups thread IDs (already sorted newest first) by how recently they
    /// were active, in the device's calendar and time zone. Dates in the
    /// future (clock skew, another device) count as today.
    static func group(
        _ threads: [(id: UUID, updatedAt: Date)],
        now: Date,
        calendar: Calendar
    ) -> [Section] {
        let today = calendar.startOfDay(for: now)
        var order: [Bucket] = []
        var members: [Bucket: [UUID]] = [:]
        for thread in threads {
            let day = calendar.startOfDay(for: thread.updatedAt)
            let daysAgo = max(0, calendar.dateComponents([.day], from: day, to: today).day ?? 0)
            let bucket: Bucket
            switch daysAgo {
            case 0: bucket = .today
            case 1: bucket = .yesterday
            case 2..<7: bucket = .previousWeek
            case 7..<30: bucket = .previousMonth
            default:
                let month = calendar.dateInterval(of: .month, for: day)?.start ?? day
                bucket = .month(month)
            }
            if members[bucket] == nil { order.append(bucket) }
            members[bucket, default: []].append(thread.id)
        }
        return order.map { Section(bucket: $0, ids: members[$0] ?? []) }
    }

    static func title(for bucket: Bucket, now: Date, calendar: Calendar, locale: Locale) -> String {
        switch bucket {
        case .today, .yesterday:
            return AssistantTranscriptDates.relativeDayTitle(
                daysAgo: bucket == .today ? 0 : 1,
                calendar: calendar,
                locale: locale
            )
        case .previousWeek:
            return String(localized: "Previous 7 Days")
        case .previousMonth:
            return String(localized: "Previous 30 Days")
        case .month(let start):
            var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide)
            if calendar.component(.year, from: start) != calendar.component(.year, from: now) {
                style = style.year()
            }
            return start.formatted(style)
        }
    }

    /// Case- and diacritic-insensitive match on the title or any message.
    /// Returns a short snippet when the match is in the conversation rather
    /// than the title.
    static func match(query: String, title: String, messages: [String]) -> (matches: Bool, snippet: String?) {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return (true, nil) }
        if title.localizedStandardContains(needle) { return (true, nil) }
        for text in messages {
            guard let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
            let lower = text.index(range.lowerBound, offsetBy: -28, limitedBy: text.startIndex) ?? text.startIndex
            let upper = text.index(range.upperBound, offsetBy: 52, limitedBy: text.endIndex) ?? text.endIndex
            var snippet = String(text[lower..<upper])
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespaces)
            if lower > text.startIndex { snippet = "…" + snippet }
            if upper < text.endIndex { snippet += "…" }
            return (true, snippet)
        }
        return (false, nil)
    }
}

/// Track the displayed fraction so a new pan can take over between spring frames.
@MainActor
final class AssistantSidebarAnimator: NSObject {
    private var link: CADisplayLink?
    private var frame: ((TimeInterval) -> Void)?
    private var firstFrame: CFTimeInterval?

    func animate(_ frame: @escaping (TimeInterval) -> Void) {
        stop()
        self.frame = frame
        firstFrame = nil
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        self.link = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Mounting the thread list can consume a frame. Start the spring
        // when it can first be drawn so that work does not skip its entrance.
        let start = firstFrame ?? link.timestamp
        firstFrame = start
        frame?(max(0, link.targetTimestamp - start))
    }

    func stop() {
        link?.invalidate()
        link = nil
        frame = nil
    }
}

// MARK: - Memory row

/// Opens Memory from either chat list, shaped like the chat rows under it.
struct AssistantMemoryRow: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: OFJSpace.s12) {
                Image(systemName: "bookmark").accessibilityHidden(true)
                Text("Memory")
                Spacer(minLength: OFJSpace.s8)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .font(.body)
            .padding(.horizontal, OFJSpace.s12)
            .frame(maxWidth: .infinity, minHeight: OFJLayout.minimumHitTarget)
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Memory")
        .accessibilityIdentifier("assistant.memory")
    }
}

// MARK: - Sidebar view

struct AssistantHistorySidebar: View {
    let progress: CGFloat
    let currentThreadID: UUID?
    let canStartNewChat: Bool
    /// Present only where Memory is available.
    var onMemory: (() -> Void)? = nil
    let closeGesture: AssistantHorizontalPan
    let onSelect: (ChatThread) -> Void
    let onNewChat: () -> Void
    let onClose: () -> Void
    let onDelete: (ChatThread) -> Void

    @Environment(ChatService.self) private var chatService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.calendar) private var environmentCalendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    @Query(sort: \ChatThread.updatedAt, order: .reverse)
    private var threads: [ChatThread]
    @Query(sort: \ChatAttachment.createdAt, order: .reverse)
    private var attachments: [ChatAttachment]

    @State private var now = Date()
    @Namespace private var searchGlass
    @State private var isSearching = false
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var renaming: ChatThread?
    @State private var renameText = ""
    @State private var deleting: ChatThread?

    private typealias Motion = AssistantSidebarMotion

    private var calendar: Calendar {
        AssistantTranscriptDates.calendar(environmentCalendar, timeZone: timeZone)
    }

    /// Lazily created empty threads stay hidden until used, as in the
    /// Conversations sheet.
    private var visibleThreads: [ChatThread] {
        threads.filter { !($0.messages ?? []).isEmpty }
    }

    private struct SearchResult: Identifiable {
        let thread: ChatThread
        let snippet: String?
        /// Keyed by the snippet too, so a row that starts matching inside
        /// the conversation rebuilds with its excerpt.
        var id: String { thread.id.uuidString + (snippet ?? "") }
    }

    private var searchResults: [SearchResult] {
        visibleThreads.compactMap { thread in
            let texts = (messages(of: thread)).map(\.text)
            let result = AssistantSidebarSections.match(query: query, title: thread.displayTitle, messages: texts)
            return result.matches ? SearchResult(thread: thread, snippet: result.snippet) : nil
        }
    }

    private func messages(of thread: ChatThread) -> [ChatMessage] {
        (thread.messages ?? []).filter { $0.role == .user || $0.role == .model }
            .sorted(by: ChatMessage.transcriptOrder)
    }

    private var libraryAttachments: [ChatAttachment] {
        Array(attachments.lazy.filter { $0.message?.thread != nil }.prefix(12))
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .opacity(Motion.frostOpacity(progress))
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                header
                if let onMemory, !isSearching {
                    AssistantMemoryRow(action: onMemory)
                        .padding(.horizontal, OFJSpace.s8)
                }
                list
                bottomBar
            }
            .opacity(Motion.contentOpacity(progress))
            .blur(radius: Motion.contentBlur(progress, reduceMotion: reduceMotion))
            .offset(x: Motion.contentOffset(progress, reduceMotion: reduceMotion))
        }
        .contentShape(Rectangle())
        .gesture(closeGesture)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
        .accessibilityIdentifier("assistant.sidebar")
        .assistantTracksCurrentDay($now)
        .alert("Rename Conversation", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Title", text: $renameText)
                .submitLabel(.done)
                .onSubmit(commitRename)
                .accessibilityIdentifier("assistant.sidebar.renameField")
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") { commitRename() }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(
            "Delete “\(deleting?.displayTitle ?? "")”?",
            isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete Conversation", role: .destructive) {
                if let deleting { onDelete(deleting) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("This removes the conversation, including its photos and files, from all your devices.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: OFJSpace.s12) {
            Text("Chats")
                .font(.title.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "sidebar.leading")
                    .font(.body.weight(.medium))
                    .frame(width: OFJLayout.minimumHitTarget, height: OFJLayout.minimumHitTarget)
                    .glassEffect(.regular.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Chats")
            .accessibilityIdentifier("assistant.sidebar.close")
        }
        .padding(.horizontal, OFJSpace.s20)
        .padding(.top, OFJSpace.s8)
        .padding(.bottom, OFJSpace.s12)
        .animation(Motion.toggleAnimation(reduceMotion: reduceMotion), value: isSearching)
    }

    // MARK: List

    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if isSearching {
                    searchContent
                } else if visibleThreads.isEmpty {
                    emptyState
                } else {
                    if !libraryAttachments.isEmpty {
                        sectionTitle("Photos & Files")
                        attachmentLibrary
                            .padding(.bottom, OFJSpace.s12)
                    }
                    let sections = AssistantSidebarSections.group(
                        visibleThreads.map { ($0.id, $0.updatedAt) },
                        now: now,
                        calendar: calendar
                    )
                    let byID = Dictionary(visibleThreads.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                    ForEach(sections, id: \.bucket) { section in
                        sectionTitle(AssistantSidebarSections.title(for: section.bucket, now: now, calendar: calendar, locale: locale))
                        ForEach(section.ids, id: \.self) { id in
                            if let thread = byID[id] {
                                threadRow(thread, snippet: nil)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, OFJSpace.s8)
            .padding(.bottom, OFJSpace.s24)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollEdgeEffectStyle(.soft, for: .all)
        .accessibilityIdentifier("assistant.sidebar.list")
    }

    @ViewBuilder
    private var searchContent: some View {
        let results = searchResults
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ForEach(visibleThreads) { thread in
                threadRow(thread, snippet: nil)
            }
        } else if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .padding(.top, OFJSpace.s40)
        } else {
            ForEach(results) { result in
                threadRow(result.thread, snippet: result.snippet)
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Conversations", systemImage: "bubble.left.and.bubble.right")
        } description: {
            Text("Past conversations with the Assistant appear here.")
        }
        .padding(.top, OFJSpace.s40)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, OFJSpace.s12)
            .padding(.top, OFJSpace.s16)
            .padding(.bottom, OFJSpace.s4)
            .accessibilityAddTraits(.isHeader)
    }

    private func threadRow(_ thread: ChatThread, snippet: String?) -> some View {
        let selected = thread.id == currentThreadID
        let busy = chatService.activeThreadID == thread.id
            || chatService.titleGenerationThreadIDs.contains(thread.id)
        return Button {
            onSelect(thread)
        } label: {
            HStack(spacing: OFJSpace.s8) {
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text(thread.displayTitle)
                        .font(.body.weight(selected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let snippet {
                        Text(snippet)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: OFJSpace.s8)
                if busy {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, OFJSpace.s12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: OFJLayout.minimumHitTarget, alignment: .leading)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                }
            }
            .contentShape(.rect(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            threadActions(thread)
        }
        .accessibilityLabel(snippet.map { "\(thread.displayTitle), \($0)" } ?? thread.displayTitle)
        .accessibilityValue(selected ? "Current conversation" : (busy ? "Updating" : ""))
        .accessibilityHint("Opens this conversation")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityActions {
            threadActions(thread)
        }
        .accessibilityIdentifier("assistant.sidebar.thread")
    }

    @ViewBuilder
    private func threadActions(_ thread: ChatThread) -> some View {
        Button {
            renameText = thread.title
            renaming = thread
        } label: {
            Label("Rename", systemImage: "pencil")
        }

        Button {
            Task { await chatService.regenerateTitle(in: thread) }
        } label: {
            Label("Regenerate Title", systemImage: "sparkles")
        }
        .disabled(chatService.titleGenerationThreadIDs.contains(thread.id))

        Divider()

        Button(role: .destructive) {
            deleting = thread
        } label: {
            Label("Delete", systemImage: "trash")
        }
        // Deleting the thread a run is writing into would strand the run.
        .disabled(chatService.activeThreadID == thread.id)
    }

    private var attachmentLibrary: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: OFJSpace.s8) {
                ForEach(libraryAttachments) { attachment in
                    Button {
                        if let thread = attachment.message?.thread { onSelect(thread) }
                    } label: {
                        Group {
                            if attachment.isImage {
                                AssistantStoredPhoto(attachment: attachment, fill: true, opensOriginal: false)
                            } else {
                                Image(systemName: attachment.isPDF ? "doc.richtext" : "doc")
                                    .font(.title3)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(Color.secondary.opacity(0.10))
                            }
                        }
                        .frame(width: 56, height: 56)
                        .clipShape(.rect(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        attachment.isImage
                            ? "Open conversation containing photo"
                            : "Open conversation containing \(attachment.filename)"
                    )
                }
            }
            .padding(.horizontal, OFJSpace.s12)
        }
        .frame(height: 56)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        let bar = Motion.barProgress(progress)
        return GlassEffectContainer(spacing: 8) {
            HStack(spacing: OFJSpace.s12) {
                Button(action: onNewChat) {
                    HStack {
                        Image(systemName: "square.and.pencil")
                        if !isSearching { Text("New Chat") }
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, isSearching ? 0 : OFJSpace.s20)
                    .frame(minWidth: 48, minHeight: 48)
                    .glassEffect(.regular.tint(.accentColor).interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(!canStartNewChat)
                .accessibilityLabel("New Chat")
                .accessibilityIdentifier("assistant.sidebar.newChat")

                if isSearching {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search chats", text: $query)
                            .focused($searchFocused)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onAppear { searchFocused = true }
                            .accessibilityIdentifier("assistant.sidebar.searchField")
                        Button(action: endSearch) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel search")
                        .accessibilityIdentifier("assistant.sidebar.searchCancel")
                    }
                    .padding(.leading, 14)
                    .frame(minHeight: 48)
                    .glassEffect(.regular, in: .capsule)
                    .glassEffectID("search", in: searchGlass)
                } else {
                    Spacer(minLength: 0)
                    Button(action: beginSearch) {
                        Image(systemName: "magnifyingglass")
                            .font(.body.weight(.medium))
                            .frame(width: 48, height: 48)
                            .glassEffect(.regular.interactive(), in: .circle)
                            .glassEffectID("search", in: searchGlass)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search Chats")
                    .accessibilityIdentifier("assistant.sidebar.search")
                }
            }
        }
        .padding(.horizontal, OFJSpace.s20)
        .padding(.top, OFJSpace.s8)
        .padding(.bottom, OFJSpace.s12)
        .opacity(bar)
        .scaleEffect(reduceMotion ? 1 : 0.94 + 0.06 * bar, anchor: .bottomLeading)
    }

    // MARK: Actions

    private func beginSearch() {
        withAnimation(Motion.toggleAnimation(reduceMotion: reduceMotion)) { isSearching = true }
    }

    private func endSearch() {
        query = ""
        searchFocused = false
        withAnimation(Motion.toggleAnimation(reduceMotion: reduceMotion)) { isSearching = false }
    }

    private func commitRename() {
        guard let thread = renaming else { return }
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !title.isEmpty, title != thread.title else { return }
        thread.title = String(title.prefix(80))
        try? thread.modelContext?.save()
    }
}
