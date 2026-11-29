// OpenFoodJournal — Assistant send shared-element flight
// AGPL-3.0 License
//
// When a draft is sent, its photos and text travel from their exact composer
// frames to their own destinations in the transcript, following the measured
// `AssistantSendPath` (X leads, Y settles later). The message is already
// persisted before anything moves: the flight conceals the destination only
// while a temporary copy is in the air, so a cancelled or timed-out flight
// just reveals the real message. Nothing here mutates storage.

import SwiftUI
import UIKit
import Observation

/// Named coordinate space shared by the composer (sources), the transcript
/// (destinations), and the flight layer that draws the travelling copies.
enum AssistantComposerStage {
    static let coordinateSpace = "ofj.assistant.stage"
}

// MARK: - Thumbnail cache

/// Decoded thumbnails keyed by attachment ID. A sent photo is seeded with its
/// draft tile's thumbnail so it renders the identical image the moment it is
/// revealed — no placeholder flash, no second decode.
@MainActor
final class AssistantComposerImageCache {
    struct Entry {
        let thumbnail: UIImage
        let pixelSize: CGSize
    }

    private var entries: [UUID: Entry] = [:]
    private var order: [UUID] = []
    private let capacity: Int

    init(capacity: Int = 32) {
        self.capacity = capacity
    }

    func entry(for id: UUID) -> Entry? {
        entries[id]
    }

    func store(_ entry: Entry, for id: UUID) {
        if entries[id] == nil { order.append(id) }
        entries[id] = entry
        while order.count > capacity, let oldest = order.first {
            order.removeFirst()
            entries[oldest] = nil
        }
    }

    /// Shares a draft's decoded thumbnail with the persisted attachment.
    func alias(_ source: UUID, to destination: UUID) {
        guard let entry = entries[source] else { return }
        store(entry, for: destination)
    }

    /// Thumbnail large enough for both the draft tile and the sent photo.
    func load(id: UUID, data: Data, displayScale: CGFloat) async -> Entry? {
        if let cached = entries[id] { return cached }
        guard let image = UIImage(data: data) else { return nil }
        let pixelSize = AssistantImageGeometry.pixelSize(of: data) ?? image.size
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let targetLongest = 240 * max(displayScale, 1)
        let factor = min(1, targetLongest / longest)
        let target = CGSize(width: image.size.width * factor, height: image.size.height * factor)
        let thumbnail = await image.byPreparingThumbnail(ofSize: target) ?? image
        let entry = Entry(thumbnail: thumbnail, pixelSize: pixelSize)
        store(entry, for: id)
        return entry
    }
}

// MARK: - Coordinator

@MainActor
@Observable
final class AssistantSendFlightCoordinator {
    enum DestinationKey: Hashable {
        case attachment(UUID)
        case text(messageID: UUID)
    }

    enum Content {
        case image(UIImage, sourceRadius: CGFloat, targetRadius: CGFloat)
        case text(String)
    }

    struct Item: Identifiable {
        let id: DestinationKey
        let source: CGRect
        let content: Content
    }

    struct Flight: Identifiable {
        let id: UUID
        let messageID: UUID
        let items: [Item]
        var startedAt: Date?
    }

    private(set) var flight: Flight?
    /// Message whose bubble fill has started arriving (last 30% of the path).
    private(set) var revealedFillMessageID: UUID?

    /// Live destination frames. Not observed: the flight layer redraws every
    /// frame while flying and reads the latest value, so a destination that
    /// moves (transcript scroll, composer contraction) is tracked live.
    @ObservationIgnored private(set) var destinations: [DestinationKey: CGRect] = [:]
    let images = AssistantComposerImageCache()
    @ObservationIgnored var reduceMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }
    @ObservationIgnored private var task: Task<Void, Never>?

    /// Longest wait for the transcript to lay the new message out.
    static let destinationTimeout: Duration = .milliseconds(650)

    // MARK: Lifecycle

    /// Starts a flight for an already-persisted message. Items are drawn at
    /// their source frames immediately so the composer can clear underneath.
    func begin(messageID: UUID, items: [Item]) {
        cancel()
        let usable = items.filter { AssistantAttachmentFlightPlan.isUsable($0.source) }
        guard !reduceMotion(), !usable.isEmpty else { return }
        let id = UUID()
        flight = Flight(id: id, messageID: messageID, items: usable, startedAt: nil)
        task = Task { [weak self] in
            await self?.run(flightID: id)
        }
    }

    /// Thread switch, tab change, backgrounding: show the real message now.
    func cancel() {
        task?.cancel()
        task = nil
        finish()
    }

    func report(_ key: DestinationKey, frame: CGRect) {
        guard let flight, flight.items.contains(where: { $0.id == key }) else { return }
        destinations[key] = frame
    }

    func isConcealed(_ key: DestinationKey) -> Bool {
        flight?.items.contains { $0.id == key } ?? false
    }

    func tracks(messageID: UUID) -> Bool {
        flight?.messageID == messageID
    }

    /// Whether the destination text bubble should show its fill yet.
    func showsBubbleFill(messageID: UUID) -> Bool {
        !isConcealed(.text(messageID: messageID)) || revealedFillMessageID == messageID
    }

    // MARK: Internals

    private func run(flightID: UUID) async {
        guard await awaitDestinations(flightID: flightID) else {
            if flight?.id == flightID { finish() }
            return
        }
        flight?.startedAt = .now
        let duration = AssistantSendPath.duration
        try? await Task.sleep(for: .seconds(duration * 0.7))
        guard !Task.isCancelled, flight?.id == flightID else { return }
        revealedFillMessageID = flight?.messageID
        try? await Task.sleep(for: .seconds(duration * 0.3))
        guard !Task.isCancelled, flight?.id == flightID else { return }
        finish()
    }

    /// Every destination must report a usable frame. Movement is tracked live
    /// during the flight, so a destination that is still scrolling only needs
    /// a short grace period rather than full stability.
    private func awaitDestinations(flightID: UUID) async -> Bool {
        let started = ContinuousClock.now
        let deadline = started.advanced(by: Self.destinationTimeout)
        var previous: [DestinationKey: CGRect] = [:]
        while ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled, let flight, flight.id == flightID else { return false }
            let current = destinations
            let readiness = Self.readiness(
                keys: flight.items.map(\.id),
                current: current,
                previous: previous,
                waitedLongEnough: ContinuousClock.now - started >= .milliseconds(120)
            )
            if readiness { return true }
            previous = current
        }
        return false
    }

    /// Pure readiness rule, exposed for tests.
    static func readiness(
        keys: [DestinationKey],
        current: [DestinationKey: CGRect],
        previous: [DestinationKey: CGRect],
        waitedLongEnough: Bool
    ) -> Bool {
        guard !keys.isEmpty else { return false }
        return keys.allSatisfy { key in
            guard let frame = current[key], AssistantAttachmentFlightPlan.isUsable(frame) else { return false }
            return waitedLongEnough || AssistantAttachmentFlightPlan.isStable(previous[key], frame, tolerance: 1)
        }
    }

    private func finish() {
        flight = nil
        revealedFillMessageID = nil
        destinations = [:]
    }
}

// MARK: - Flight layer

/// Pass-through layer that draws the travelling copies. Placed over the
/// conversation in the same named coordinate space as sources/destinations.
struct AssistantSendFlightLayer: View {
    let coordinator: AssistantSendFlightCoordinator

    var body: some View {
        if let flight = coordinator.flight {
            TimelineView(.animation(minimumInterval: nil, paused: flight.startedAt == nil)) { context in
                let time = flight.startedAt.map {
                    context.date.timeIntervalSince($0) / AssistantSendPath.duration
                } ?? 0
                ZStack(alignment: .topLeading) {
                    ForEach(flight.items) { item in
                        ghost(item, time: min(max(time, 0), 1), started: flight.startedAt != nil)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func ghost(_ item: AssistantSendFlightCoordinator.Item, time: Double, started: Bool) -> some View {
        let target = started ? coordinator.destinations[item.id] : nil
        switch item.content {
        case .image(let image, let sourceRadius, let targetRadius):
            let frame = target.map {
                AssistantSendPath.frame(from: item.source, to: $0, at: time, scalesToTarget: true)
            } ?? item.source
            let radius = target == nil
                ? sourceRadius
                : AssistantSendPath.cornerRadius(from: sourceRadius, to: targetRadius, at: time)
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: frame.width, height: frame.height)
                .clipShape(.rect(cornerRadius: radius, style: .continuous))
                .shadow(color: .black.opacity(0.10), radius: 8, y: 3)
                .position(x: frame.midX, y: frame.midY)
        case .text(let text):
            // The copy wraps at its destination width from the first moving
            // frame so the line breaks it lands with are the ones it flew with.
            let size = target?.size ?? item.source.size
            let start = CGRect(origin: item.source.origin, size: size)
            let frame = target.map {
                AssistantSendPath.frame(from: start, to: $0, at: time, scalesToTarget: false)
            } ?? start
            Text(text)
                .font(.body)
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .frame(width: max(1, frame.width), alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: max(1, frame.width), height: max(1, frame.height), alignment: .topLeading)
                .position(x: frame.midX, y: frame.midY)
        }
    }
}

// MARK: - Destination reporting

extension View {
    /// Reports this view's frame as a send-flight destination while a flight
    /// for its message is pending, and hides it until the copy lands.
    func assistantSendDestination(
        _ key: AssistantSendFlightCoordinator.DestinationKey,
        coordinator: AssistantSendFlightCoordinator?
    ) -> some View {
        modifier(AssistantSendDestinationModifier(key: key, coordinator: coordinator))
    }
}

private struct AssistantSendDestinationModifier: ViewModifier {
    let key: AssistantSendFlightCoordinator.DestinationKey
    let coordinator: AssistantSendFlightCoordinator?

    func body(content: Content) -> some View {
        let concealed = coordinator?.isConcealed(key) ?? false
        content
            .opacity(concealed ? 0 : 1)
            .background {
                // An edit can reuse the same bubble at exactly the same frame.
                // Mount a fresh probe for each flight, including on a stationary row.
                if concealed, let coordinator, let flightID = coordinator.flight?.id {
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .named(AssistantComposerStage.coordinateSpace))
                        } action: { frame in
                            guard coordinator.flight?.id == flightID else { return }
                            coordinator.report(key, frame: frame)
                        }
                        .id(flightID)
                }
            }
    }
}
